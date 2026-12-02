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

class ChatReactionsTest < Redmine::IntegrationTest
  include ChatTestHelper
  include ActionCable::TestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_react_toggles_and_shows_who
    message = say(direct_chat, jsmith, 'truck is ready')
    log_user('dlopper', 'foo')
    post "/chat/messages/#{message.id}/reactions", params: { emoji: '👍' }, as: :json
    assert_response :success
    assert_equal [{ 'emoji' => '👍', 'user_ids' => [3], 'names' => ['Dave Lopper'] }], response.parsed_body['reactions']

    post "/chat/messages/#{message.id}/reactions", params: { emoji: '👍' }, as: :json
    assert_equal [], response.parsed_body['reactions'], 'tapping it again takes it away'
  end

  def test_reactions_go_live_to_members
    message = say(direct_chat, jsmith, 'truck is ready')
    log_user('dlopper', 'foo')
    assert_broadcasts(ChatChannel.broadcasting_for('user:2'), 1) do
      post "/chat/messages/#{message.id}/reactions", params: { emoji: '✅' }, as: :json
    end
  end

  def test_only_the_offered_emoji_and_only_members
    message = say(direct_chat, jsmith, 'truck is ready')
    log_user('dlopper', 'foo')
    post "/chat/messages/#{message.id}/reactions", params: { emoji: '💩' }, as: :json
    assert_response :unprocessable_content

    reset!
    log_user('admin', 'admin')
    post "/chat/messages/#{message.id}/reactions", params: { emoji: '👍' }, as: :json
    assert_response :not_found
    assert_equal 0, ChatReaction.count
  end

  def test_deleting_a_message_drops_its_reactions
    message = say(direct_chat, jsmith, 'oops')
    message.toggle_reaction!(dlopper, '👀')
    message.delete_for_everyone!
    assert_equal 0, ChatReaction.count
    assert_equal [], message.as_json_for(dlopper)[:reactions]
  end
end
