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

class ChatMessageTest < ActiveSupport::TestCase
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_needs_text_or_files
    message = direct_chat.messages.new(user: jsmith, kind: 'text')
    message.body = '  '
    assert_not message.save
    message.body = 'x' * (ChatMessage::MAX_LENGTH + 1)
    assert_not message.save
  end

  def test_secret_text_is_never_in_lists_or_broadcasts
    message = say(direct_chat, jsmith, 'alarm 9911', secret: true)
    assert message.expires_at > 23.hours.from_now
    [message.as_json_for(nil), message.as_json_for(dlopper), message.as_json_for(dlopper, preview: true)].each do |json|
      assert_not_includes json.to_json, '9911'
    end
    assert_not_includes message.preview, '9911'
  end

  def test_reveal_shows_it_to_that_person_and_is_logged
    message = say(direct_chat, jsmith, 'alarm 9911', secret: true)
    assert_nil message.as_json_for(dlopper, reveal: true)[:body], 'not before revealing'
    message.reveal!(dlopper)
    json = message.as_json_for(dlopper, reveal: true)
    assert_equal 'alarm 9911', json[:body]
    assert_equal [dlopper.name], json[:seen_by]
    assert_nil message.as_json_for(jsmith, reveal: true)[:body], 'each person reveals for themselves'
  end

  def test_expired_secrets_are_wiped_with_their_files
    message = say(direct_chat, jsmith, 'alarm 9911', secret: true)
    attachment = Attachment.create!(file: mock_file, author: jsmith, container: message)
    message.update_column(:expires_at, 1.minute.ago)
    assert_equal 1, ChatMessage.purge_expired
    message.reload
    assert_nil message.body_ciphertext
    assert_not Attachment.exists?(attachment.id)
    assert message.as_json_for(dlopper)[:expired]
    assert_equal 0, ChatMessage.purge_expired
  end

  def test_files_only_for_members_and_secrets_only_after_revealing
    chat = direct_chat
    message = say(chat, jsmith, 'photo')
    attachment = Attachment.create!(file: mock_file, author: jsmith, container: message)
    assert attachment.visible?(dlopper)
    assert_not attachment.visible?(User.find(1))
    secret = say(chat, jsmith, '', secret: true, attachments: [Attachment.create!(file: mock_file, author: jsmith)])
    file = secret.attachments.first
    assert_not file.visible?(dlopper)
    secret.reveal!(dlopper)
    assert file.reload.visible?(dlopper)
  end

  def test_only_unused_files_of_the_sender_attach
    mine = Attachment.create!(file: mock_file, author: jsmith)
    theirs = Attachment.create!(file: mock_file, author: dlopper)
    message = direct_chat.messages.new(user: jsmith, kind: 'text')
    message.body = ''
    message.attach_tokens([mine.token, theirs.token], jsmith)
    assert message.save
    assert_equal [mine.id], message.attachments.map(&:id)
  end

  def test_delete_for_everyone
    message = say(direct_chat, jsmith, 'oops')
    message.delete_for_everyone!
    json = message.reload.as_json_for(dlopper)
    assert json[:deleted]
    assert_nil json[:body]
  end

  def test_a_voice_message_previews_as_one
    file = Tempfile.new(['voice', '.webm'])
    file.write('pretend audio')
    file.rewind
    attachment = Attachment.create!(file: Rack::Test::UploadedFile.new(file.path, 'audio/webm'), author: jsmith)
    message = direct_chat.messages.new(user: jsmith, kind: 'text')
    message.body = ''
    message.attach_tokens([attachment.token], jsmith)
    message.save!
    assert_equal "\u{1F3A4} Voice message", message.preview
  end
end
