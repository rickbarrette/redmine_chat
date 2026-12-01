#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

require File.expand_path('../test_helper', __dir__)

class ChatSoundsTest < Redmine::IntegrationTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup do
    setup_chat
    RedmineChat::Sounds::NAMES.each { |name| RedmineChat::Sounds.remove(name) }
  end

  teardown do
    RedmineChat::Sounds::NAMES.each { |name| RedmineChat::Sounds.remove(name) }
    teardown_chat
  end

  # A tiny valid WAV: 16-bit mono silence
  def wav_bytes
    samples = "\x00\x00".b * 100
    'RIFF'.b + [36 + samples.bytesize].pack('V') + 'WAVEfmt '.b + [16, 1, 1, 8000, 16_000, 2, 16].pack('VvvVVvv') +
      'data'.b + [samples.bytesize].pack('V') + samples
  end

  def sound_file(bytes, name = 'sound.wav', type = 'audio/wav')
    file = Tempfile.new([File.basename(name, '.*'), File.extname(name)])
    file.binmode
    file.write(bytes)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, type, true)
  end

  def test_admin_uploads_plays_and_removes_a_sound
    log_user('admin', 'admin')
    post '/chat/sounds/receive', params: { sound: sound_file(wav_bytes) }
    assert_response :success
    url = response.parsed_body['urls']['receive']
    assert_match %r{/chat/sounds/receive\?v=\d+}, url
    assert RedmineChat::Sounds.file('receive').end_with?('receive.wav')

    get url
    assert_response :success
    assert_equal 'audio/wav', response.media_type
    assert_equal wav_bytes, response.body.b

    delete '/chat/sounds/receive'
    assert_response :success
    assert_nil RedmineChat::Sounds.file('receive')
    get '/chat/sounds/receive'
    assert_response :not_found
  end

  def test_format_comes_from_the_file_not_its_name
    log_user('admin', 'admin')
    post '/chat/sounds/send', params: { sound: sound_file('<html>not a sound</html>', 'evil.mp3', 'audio/mpeg') }
    assert_response :unprocessable_content
    assert_nil RedmineChat::Sounds.file('send')

    post '/chat/sounds/send', params: { sound: sound_file(wav_bytes, 'named-wrong.mp3', 'audio/mpeg') }
    assert_response :success
    assert RedmineChat::Sounds.file('send').end_with?('send.wav'), 'saved as what it really is'
  end

  def test_too_big_is_refused
    log_user('admin', 'admin')
    post '/chat/sounds/send', params: { sound: sound_file(wav_bytes + ("\x00".b * RedmineChat::Sounds::MAX_SIZE)) }
    assert_response :unprocessable_content
    assert_nil RedmineChat::Sounds.file('send')
  end

  def test_only_admins_upload_and_only_chat_users_listen
    log_user('jsmith', 'jsmith')
    post '/chat/sounds/send', params: { sound: sound_file(wav_bytes) }
    assert_response :forbidden
    delete '/chat/sounds/send'
    assert_response :forbidden

    RedmineChat::Sounds.save('send', sound_file(wav_bytes))
    get '/chat/sounds/send'
    assert_response :success

    reset!
    get '/chat/sounds/send'
    assert_response :redirect, 'not signed in'
  end

  def test_custom_choice_shows_once_a_sound_is_uploaded
    log_user('jsmith', 'jsmith')
    get '/my/account'
    assert_select 'select[name="pref[chat_sound]"] option[value=custom]', 0

    RedmineChat::Sounds.save('receive', sound_file(wav_bytes))
    get '/my/account'
    assert_select 'select[name="pref[chat_sound]"] option[value=custom]'
    put '/my/account', params: { user: { firstname: 'John' }, pref: { chat_sound: 'custom' } }
    assert_equal 'custom', jsmith.pref.reload.chat_sound

    get '/my/page'
    assert_includes response.body, '"sound":"custom"'
    assert_match %r{"soundUrls":\{"receive":"/chat/sounds/receive\?v=\d+"\}}, response.body
  end

  def test_settings_page_has_the_uploads
    log_user('admin', 'admin')
    get '/settings/plugin/redmine_chat'
    assert_response :success
    assert_select '.chat-sound-setting[data-name=send] input[type=file]'
    assert_select '.chat-sound-setting[data-name=receive] input[type=file]'
  end
end
