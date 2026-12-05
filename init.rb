#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

Redmine::Plugin.register :redmine_chat do
  name 'Redmine Chat plugin'
  author 'Rick Barrette'
  description 'Direct and group chat inside Redmine: live messages, push notifications on phones, popups on ' \
              'desktops, photos and files, issue links, and secret messages for sensitive information'
  version '2026.12.4'
  url 'https://github.com/rickbarrette/redmine_chat'
  author_url 'https://barrettefabrication.com'
  requires_redmine version_or_higher: '7.0.0'

  settings default: RedmineChat::DEFAULTS.dup, partial: 'settings/redmine_chat'

  # Given through roles, like other global permissions. Admins always have it.
  permission :use_chat, { chat: [:index], chat_conversations: [:index, :show, :create, :update, :read, :mute],
                          chat_messages: [:index, :create, :reveal, :destroy], chat_uploads: [:create],
                          chat_reminders: [:index, :create, :act],
                          chat_push_subscriptions: [:create, :destroy] },
             global: true, require: :loggedin

  menu :top_menu, :chat, { controller: 'chat', action: 'index' }, caption: :label_chat, after: :my_page,
       if: proc { RedmineChat.allowed?(User.current) }, html: { class: 'chat-menu' }
end

RedmineChat.setup
