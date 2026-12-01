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

class ChatMarkdownTest < ActiveSupport::TestCase
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def html(text)
    RedmineChat::Markdown.to_html(text)
  end

  def test_formats_markdown
    assert_includes html('**bold** and _it_'), '<strong>bold</strong>'
    assert_includes html('**bold** and _it_'), '<em>it</em>'
    assert_includes html("- one\n- two"), '<li>one</li>'
    assert_includes html('`code`'), '<code>code</code>'
    assert_includes html('~~gone~~'), '<del>gone</del>'
  end

  def test_a_new_line_is_a_line_break
    assert_includes html("one\ntwo"), '<br>'
  end

  def test_links_urls
    assert_includes html('see https://example.com/a?b=1'), 'href="https://example.com/a?b=1"'
  end

  def test_strips_unsafe_html
    out = html("<script>alert(1)</script><img src=x onerror=alert(2)> <b onclick=\"y\">b</b>")
    assert_not_includes out, '<script'
    assert_not_includes out, 'onerror'
    assert_not_includes out, 'javascript:'
    assert_not_includes out, 'onclick'
    assert_not_includes html('[x](javascript:alert(3))'), 'javascript:'
  end

  def test_images_become_links
    out = html('![truck](https://example.com/truck.jpg)')
    assert_not_includes out, '<img'
    assert_includes out, 'href="https://example.com/truck.jpg"'
    assert_includes out, '>truck</a>'
  end

  def test_preview_is_plain_text
    message = say(direct_chat, jsmith, "**Truck** is _ready_\n\n- keys at desk")
    assert_equal 'Truck is ready keys at desk', message.preview
  end

  def test_json_has_html_only_when_the_text_can_be_seen
    message = say(direct_chat, jsmith, '**ready**')
    json = message.as_json_for(dlopper)
    assert_includes json[:html], '<strong>ready</strong>'
    assert_equal 'ready', json[:preview]
    assert_equal '**ready**', json[:body]

    secret = say(direct_chat, jsmith, '**9911**', secret: true)
    assert_nil secret.as_json_for(dlopper)[:html]
    secret.reveal!(dlopper)
    assert_includes secret.as_json_for(dlopper, reveal: true)[:html], '9911'

    message.delete_for_everyone!
    assert_nil message.as_json_for(dlopper)[:html]
  end

  def test_system_messages_are_not_formatted
    message = direct_chat.messages.create!(user: jsmith, kind: 'system', body: 'John_Smith added Dave_Lopper')
    assert_equal 'John_Smith added Dave_Lopper', message.preview
    assert_nil message.as_json_for(dlopper)[:html]
  end
end
