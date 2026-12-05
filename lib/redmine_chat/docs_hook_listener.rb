#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineChat
  # The staff guide in doc/. redmine_qbo's {{qbo_doc_index}} wiki macro lists it through the :qbo_docs hook, and
  # {{qbo_value(chat.*)}} shows these settings in it. Without redmine_qbo nothing calls these hooks.
  class DocsHookListener < Redmine::Hook::Listener
    def qbo_docs(_context = {})
      { name: 'chat', title: 'Chat', plugin: :redmine_chat, position: 200 }
    end

    def qbo_doc_values(_context = {})
      hours = (RedmineChat.secret_lifetime / 1.hour).to_i
      minutes = (RedmineChat.email_delay / 1.minute).to_i
      { 'chat.secret_hours' => hours.to_s,
        'chat.email_delay' => minutes.zero? ? 'turned off' : "sent once a chat has been unread for #{minutes} minutes",
        'chat.reminder_time' => Time.zone.parse(RedmineChat::Reminders.default_time).strftime('%-l:%M %p') }
    end
  end
end
