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

class ChatApiTest < Redmine::IntegrationTest
  include ChatTestHelper
  include ActiveJob::TestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_people_without_the_permission_get_no_chat
    log_user('rhill', 'foo')
    get '/chat'
    assert_response :forbidden
    get '/projects'
    assert_not_includes response.body, 'window.RedmineChat'
    assert_select '#top-menu a.chat-menu', 0
  end

  def test_signed_out_pages_stop_this_devices_notifications
    get '/login'
    assert_includes response.body, 'chat_signout'
  end

  def test_chat_page_and_every_page_load_the_chat
    log_user('jsmith', 'jsmith')
    get '/chat'
    assert_response :success
    assert_select '#chat-page'
    assert_includes response.body, 'window.RedmineChat'
    assert_includes response.body, '"vapidKey":"'
    get '/projects'
    assert_select '#top-menu a.chat-menu'
  end

  def test_start_a_chat_send_and_read
    log_user('jsmith', 'jsmith')
    post '/chat/conversations', params: { user_ids: [3] }, as: :json
    assert_response :created
    chat = response.parsed_body
    assert_equal 'direct', chat['kind']
    assert_equal dlopper.name, chat['title']

    post "/chat/conversations/#{chat['id']}/messages", params: { body: 'Truck is ready, see #1' }, as: :json
    assert_response :created
    assert_equal 'Truck is ready, see #1', response.parsed_body['body']

    reset!
    log_user('dlopper', 'foo')
    get '/chat/conversations'
    list = response.parsed_body
    assert_equal 1, list['unread_total']
    assert_equal 'Truck is ready, see #1', list['conversations'].first['last_message']['body']

    get "/chat/conversations/#{chat['id']}/messages"
    assert_equal ['Truck is ready, see #1'], response.parsed_body['messages'].map { |m| m['body'] }

    post "/chat/conversations/#{chat['id']}/read", as: :json
    assert_equal 0, response.parsed_body['unread_total']
  end

  def test_group_chat_rename_add_and_leave
    log_user('jsmith', 'jsmith')
    post '/chat/conversations', params: { user_ids: [3, 1], name: 'Crew' }, as: :json
    id = response.parsed_body['id']
    assert_equal 'Crew', response.parsed_body['title']
    patch "/chat/conversations/#{id}", params: { name: 'Shop' }, as: :json
    assert_equal 'Shop', response.parsed_body['title']
    delete "/chat/conversations/#{id}/membership"
    assert_response :no_content
    get "/chat/conversations/#{id}"
    assert_response :not_found
  end

  def test_only_members_read_a_chat_and_its_files
    chat = direct_chat
    message = say(chat, jsmith, 'photo')
    attachment = Attachment.create!(file: mock_file, author: jsmith, container: message)
    log_user('admin', 'admin')
    get "/chat/conversations/#{chat.id}/messages"
    assert_response :not_found
    get "/attachments/download/#{attachment.id}/#{attachment.filename}"
    assert_response :forbidden
    reset!
    log_user('dlopper', 'foo')
    get "/attachments/download/#{attachment.id}/#{attachment.filename}"
    assert_response :success
  end

  def test_upload_then_send_with_the_file
    chat = direct_chat
    log_user('jsmith', 'jsmith')
    post '/chat/uploads', params: { file: uploaded_test_file('testfile.txt', 'text/plain') }
    assert_response :created
    token = response.parsed_body['token']
    post "/chat/conversations/#{chat.id}/messages", params: { body: '', tokens: [token] }, as: :json
    assert_response :created
    assert_equal ['testfile.txt'], response.parsed_body['attachments'].map { |a| a['filename'] }
  end

  def test_reveal_a_secret_and_delete_your_own
    chat = direct_chat
    secret = say(chat, jsmith, 'alarm 9911', secret: true)
    reset!
    log_user('dlopper', 'foo')
    get "/chat/conversations/#{chat.id}/messages"
    assert_not_includes response.body, '9911'
    post "/chat/messages/#{secret.id}/reveal"
    assert_equal 'alarm 9911', response.parsed_body['body']
    assert ChatSecretReveal.exists?(message_id: secret.id, user_id: 3)
    delete "/chat/messages/#{secret.id}"
    assert_response :forbidden

    secret.update_column(:expires_at, 1.minute.ago)
    post "/chat/messages/#{secret.id}/reveal"
    assert_response :gone
  end

  def test_people_and_issue_lookups
    log_user('jsmith', 'jsmith')
    get '/chat/users'
    ids = response.parsed_body['users'].map { |u| u['id'] }
    assert_includes ids, 3
    assert_includes ids, 1
    assert_not_includes ids, 4, 'rhill cannot chat'
    assert_not_includes ids, 2, 'not yourself'

    get '/chat/issues', params: { ids: '1,4' }
    subjects = response.parsed_body['issues'].to_h { |i| [i['id'], i['subject']] }
    assert_equal Issue.find(1).subject, subjects[1]
    assert_nil subjects[4], 'issue 4 is in a private project jsmith cannot see' unless Issue.find(4).visible?(jsmith)
  end

  def test_discuss_an_issue
    log_user('jsmith', 'jsmith')
    post '/chat/issues/1/discuss'
    chat = ChatConversation.find_by(issue_id: 1)
    assert_redirected_to "/chat/c/#{chat.id}"
    get '/issues/1'
    assert_select 'form.chat-discuss-form[action="/chat/issues/1/discuss"]'
  end

  def test_devices_register_and_move_to_whoever_signs_in
    subscription = { endpoint: 'https://push.example/device', keys: { p256dh: 'k', auth: 'a' } }
    log_user('jsmith', 'jsmith')
    post '/chat/push_subscriptions', params: { subscription: subscription }, as: :json
    assert_response :created
    reset!
    log_user('dlopper', 'foo')
    post '/chat/push_subscriptions', params: { subscription: subscription }, as: :json
    assert_equal [3], ChatPushSubscription.pluck(:user_id)
    delete '/chat/push_subscriptions', params: { endpoint: subscription[:endpoint] }, as: :json
    assert_equal 0, ChatPushSubscription.count
  end

  def test_my_account_chat_choices
    log_user('jsmith', 'jsmith')
    get '/my/account'
    assert_select 'select[name="pref[chat_email]"]'
    assert_select 'select[name="pref[chat_sound]"] option[value=retro]'
    assert_equal 'beep', jsmith.pref.chat_sound, 'beep until someone chooses'
    put '/my/account', params: { user: { firstname: 'John' }, pref: { chat_email: 'never', chat_sound: 'retro' } }
    jsmith.pref.reload
    assert_equal 'never', jsmith.pref.chat_email
    assert_equal 'retro', jsmith.pref.chat_sound
    put '/my/account', params: { user: { firstname: 'John' }, pref: { chat_sound: 'off' } }
    assert_equal 'off', jsmith.pref.reload.chat_sound
    get '/my/page'
    assert_includes response.body, '"sound":"off"'
  end

  def test_earlier_on_off_sound_choice_still_reads
    pref = jsmith.pref
    pref[:chat_sound] = '0'
    assert_equal 'off', pref.chat_sound
    pref[:chat_sound] = '1'
    assert_equal 'beep', pref.chat_sound
  end

  def test_service_worker_push_script_is_public
    with_settings login_required: '1' do
      get '/chat/service-worker-push.js'
      assert_response :success
      assert_includes response.body, 'showNotification'
      assert_includes response.body, 'pushsubscriptionchange'
      assert_match %r{"/assets/plugin_assets/redmine_chat/chat-badge(-\h+)?\.png"}, response.body
      get '/chat/sw.js'
      assert_includes response.body, 'importScripts("/chat/service-worker-push.js?v='
    end
  end

  def test_pwa_service_worker_imports_chat_push_and_adds_a_shortcut
    skip 'redmine_pwa not installed' unless RedmineChat.pwa?
    get '/service-worker.js'
    assert_includes response.body, 'importScripts("/chat/service-worker-push.js?v='
    get '/manifest.webmanifest'
    assert_includes JSON.parse(response.body)['shortcuts'].map { |s| s['url'] }, '/chat'
  end

  def test_chat_list_says_who_is_online
    direct_chat
    RedmineChat::Presence.connect(3)
    log_user('jsmith', 'jsmith')
    get '/chat/conversations', as: :json
    assert_equal [3], response.parsed_body['online']
  end

  def test_my_account_saves_quiet_hours
    log_user('jsmith', 'jsmith')
    get '/my/account'
    assert_select 'input[type=time][name="pref[chat_quiet_from]"]'
    put '/my/account', params: { user: { firstname: 'John' }, pref: { chat_quiet_from: '18:00', chat_quiet_to: '07:00' } }
    jsmith.pref.reload
    assert_equal %w[18:00 07:00], [jsmith.pref.chat_quiet_from, jsmith.pref.chat_quiet_to]
  end
end
