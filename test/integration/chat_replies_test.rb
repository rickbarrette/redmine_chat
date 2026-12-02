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

class ChatRepliesTest < Redmine::IntegrationTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_reply_quotes_the_message
    chat = direct_chat
    original = say(chat, jsmith, '**Truck** is ready')
    log_user('dlopper', 'foo')
    post "/chat/conversations/#{chat.id}/messages", params: { body: 'On my way', reply_to_id: original.id }, as: :json
    assert_response :created
    assert_equal({ 'id' => original.id, 'user_id' => 2, 'user_name' => 'John Smith', 'preview' => 'Truck is ready' },
                 response.parsed_body['reply_to'])

    get "/chat/conversations/#{chat.id}/messages", as: :json
    assert_equal original.id, response.parsed_body['messages'].last['reply_to']['id']
  end

  def test_quoting_a_secret_or_deleted_message_never_shows_its_text
    chat = direct_chat
    secret = say(chat, jsmith, 'gate 9911', secret: true)
    reply = say(chat, dlopper, 'thanks', reply_to: secret)
    assert_not_includes reply.as_json_for(jsmith).to_json, '9911'

    gone = say(chat, jsmith, 'oops wrong chat')
    later = say(chat, dlopper, 'what?', reply_to: gone)
    gone.delete_for_everyone!
    assert_equal 'Message deleted', ChatMessage.find(later.id).as_json_for(jsmith)[:reply_to][:preview]
  end

  def test_a_message_from_another_chat_is_not_quoted
    other = ChatConversation.direct_between(jsmith, rhill)
    elsewhere = say(other, jsmith, 'private')
    chat = direct_chat
    log_user('dlopper', 'foo')
    post "/chat/conversations/#{chat.id}/messages", params: { body: 'hi', reply_to_id: elsewhere.id }, as: :json
    assert_response :created
    assert_nil response.parsed_body['reply_to'], "ignored: only this chat's messages can be answered"
  end
end
