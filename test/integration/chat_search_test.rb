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

class ChatSearchTest < Redmine::IntegrationTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_finds_text_in_my_chats_newest_first
    chat = direct_chat
    old = say(chat, jsmith, 'The BLUE truck needs brakes')
    say(chat, dlopper, 'ok')
    newer = say(chat, dlopper, 'blue truck is done')
    log_user('jsmith', 'jsmith')
    get '/chat/search', params: { q: 'blue truck' }
    assert_response :success
    results = response.parsed_body['results']
    assert_equal [newer.id, old.id], results.pluck('id')
    hit = results.last
    assert_equal 'The BLUE truck needs brakes', hit['snippet']
    assert_equal 'BLUE truck', hit['snippet'][hit['match_at'], hit['match_length']]
    assert_equal 'Dave Lopper', hit['title']
    assert response.parsed_body['complete']
  end

  def test_never_secret_deleted_or_other_peoples_chats
    say(direct_chat, jsmith, 'gate code 9911', secret: true)
    gone = say(direct_chat, jsmith, 'code 9911 again')
    gone.delete_for_everyone!
    say(ChatConversation.direct_between(dlopper, rhill), dlopper, 'their code 9911')
    log_user('jsmith', 'jsmith')
    get '/chat/search', params: { q: '9911' }
    assert_equal [], response.parsed_body['results']
  end

  def test_needs_two_characters
    say(direct_chat, jsmith, 'a')
    log_user('jsmith', 'jsmith')
    get '/chat/search', params: { q: 'a' }
    assert_equal [], response.parsed_body['results']
  end
end
