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

class ChatPushRenewTest < Redmine::IntegrationTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup do
    setup_chat
    @old = ChatPushSubscription.register(User.find(3), endpoint: 'https://push.example/old', p256dh: 'k1', auth: 'secret1')
  end
  teardown { teardown_chat }

  def renew(auth, endpoint: 'https://push.example/new')
    post '/chat/push_subscriptions/renew', as: :json,
         params: { old_subscription: { endpoint: 'https://push.example/old', keys: { auth: auth } },
                   subscription: { endpoint: endpoint, keys: { p256dh: 'k2', auth: 'secret2' } } }
  end

  def test_the_service_worker_moves_a_device_to_its_new_subscription_without_a_login
    renew('secret1')
    assert_response :no_content
    @old.reload
    assert_equal 'https://push.example/new', @old.endpoint
    assert_equal ChatPushSubscription.digest('https://push.example/new'), @old.endpoint_digest
    assert_equal 'secret2', @old.auth
    assert_equal 3, @old.user_id
  end

  def test_needs_the_old_subscriptions_secret
    renew('guess')
    assert_response :not_found
    assert_equal 'https://push.example/old', @old.reload.endpoint
  end

  def test_drops_the_old_row_when_the_page_registered_the_new_one_first
    ChatPushSubscription.register(User.find(3), endpoint: 'https://push.example/new', p256dh: 'k2', auth: 'secret2')
    renew('secret1')
    assert_response :no_content
    assert_not ChatPushSubscription.exists?(@old.id)
  end
end
