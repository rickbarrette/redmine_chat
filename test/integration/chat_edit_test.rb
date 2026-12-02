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

class ChatEditTest < Redmine::IntegrationTest
  include ChatTestHelper
  include ActiveJob::TestHelper
  include ActionCable::TestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_sender_edits_within_the_window
    message = say(direct_chat, jsmith, 'Truck is redy')
    log_user('jsmith', 'jsmith')
    assert_broadcasts(ChatChannel.broadcasting_for('user:3'), 1) do
      assert_no_enqueued_jobs(only: ChatPushJob) do
        patch "/chat/messages/#{message.id}", params: { body: 'Truck is ready' }, as: :json
      end
    end
    assert_response :success
    assert_equal 'Truck is ready', response.parsed_body['body']
    assert response.parsed_body['edited']
    assert_equal 'Truck is ready', ChatMessage.find(message.id).body
  end

  def test_not_after_the_window_nor_someone_elses_nor_secret
    message = say(direct_chat, jsmith, 'Truck is ready')
    log_user('dlopper', 'foo')
    patch "/chat/messages/#{message.id}", params: { body: 'hacked' }, as: :json
    assert_response :forbidden

    reset!
    log_user('jsmith', 'jsmith')
    message.update_column(:created_at, 20.minutes.ago)
    patch "/chat/messages/#{message.id}", params: { body: 'late' }, as: :json
    assert_response :forbidden

    secret = say(direct_chat, jsmith, 'gate 9911', secret: true)
    patch "/chat/messages/#{secret.id}", params: { body: 'gate 1234' }, as: :json
    assert_response :forbidden
    assert_equal 'Truck is ready', ChatMessage.find(message.id).body
  end

  def test_an_edit_cannot_empty_a_message
    message = say(direct_chat, jsmith, 'Truck is ready')
    log_user('jsmith', 'jsmith')
    patch "/chat/messages/#{message.id}", params: { body: '  ' }, as: :json
    assert_response :unprocessable_content
  end
end
