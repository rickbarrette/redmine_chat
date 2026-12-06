#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Push notifications for a new message to someone's phones and browsers, unless they've read it already. Sent
# through redmine_pwa; chat's script in its service worker shows them.
class ChatPushJob < ApplicationJob
  def perform(message_id, user_id)
    return unless RedmineChat.push?

    RedmineChat::PushHandover.run
    message = ChatMessage.find_by(id: message_id)
    user = User.active.find_by(id: user_id)
    return unless message && user && !message.deleted?

    membership = message.conversation.membership_for(user)
    return if membership.nil? || !membership.alerts_for?(message) || membership.last_read_message_id >= message.id
    return if RedmineChat::QuietHours.quiet?(user) && !message.urgent?

    payload = RedmineChat::Notifier.push_payload(message, user).to_json
    RedminePwa::Push.send_to(user, payload, due_at: scheduled_at || enqueued_at)
  end
end
