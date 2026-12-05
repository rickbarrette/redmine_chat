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

# The staff guide in doc/, for redmine_qbo's {{qbo_doc_index}} (through the :qbo_docs hook)
class ChatDocsTest < ActiveSupport::TestCase
  def listener
    RedmineChat::DocsHookListener.instance
  end

  def test_the_guide_has_pages_with_titles
    pages = Dir[File.expand_path('../../doc/*.md', __dir__)]
    assert pages.any?
    pages.each { |page| assert_match(/\A# \S/, File.read(page), "#{File.basename(page)} starts with its title") }
  end

  def test_the_guide_shows_the_chat_settings
    with_settings plugin_redmine_chat: { 'secret_hours' => '12', 'email_delay_minutes' => '30', 'reminder_time' => '07:30' } do
      values = listener.qbo_doc_values
      assert_equal '12', values['chat.secret_hours']
      assert_equal 'sent once a chat has been unread for 30 minutes', values['chat.email_delay']
      assert_equal '7:30 AM', values['chat.reminder_time']
    end
    with_settings plugin_redmine_chat: { 'email_delay_minutes' => '0' } do
      assert_equal 'turned off', listener.qbo_doc_values['chat.email_delay']
    end
  end

  def test_redmine_qbo_lists_the_guide
    skip 'redmine_qbo is not installed' unless defined?(RedmineQbo::Docs)

    source = RedmineQbo::Docs.source('chat')
    assert source
    assert_equal File.expand_path('../../doc', __dir__), File.expand_path(source.path)
    assert_equal '24', RedmineQbo::Docs.values['chat.secret_hours']
  end
end
