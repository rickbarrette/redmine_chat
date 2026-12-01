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

# What needs the session directly: someone signed in as another person (redmine_impersonate)
class ChatMessagesControllerTest < Redmine::ControllerTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_secrets_stay_closed_while_signed_in_as_someone_else
    secret = say(direct_chat, jsmith, 'alarm 9911', secret: true)
    @request.session[:user_id] = 3
    @request.session[:true_user_id] = 1
    post :reveal, params: { id: secret.id }
    assert_response :forbidden
    assert_not ChatSecretReveal.exists?
  end
end

class ChatPushSubscriptionsControllerTest < Redmine::ControllerTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_admin_device_stays_theirs_while_signed_in_as_someone_else
    @request.session[:user_id] = 3
    @request.session[:true_user_id] = 1
    post :create, params: { subscription: { endpoint: 'https://push.example/x', keys: { p256dh: 'k', auth: 'a' } } }
    assert_response :no_content
    assert_equal 0, ChatPushSubscription.count
  end
end
