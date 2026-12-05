#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Emails a conversation's unread messages a while after they arrive, if they're still unread. One email covers
# every message since the last one, so a busy chat doesn't send one email per message.
class ChatUnreadMailJob < ApplicationJob
  def perform(membership_id, message_id)
    membership = ChatMembership.find_by(id: membership_id)
    return unless membership && (!membership.muted? || membership.mention_pending?)

    seen = [membership.last_read_message_id, membership.emailed_through_message_id].max
    return if seen >= message_id

    user = membership.user
    return unless wants_email?(user)

    # During their quiet hours: check again when they end
    if (quiet_until = RedmineChat::QuietHours.ends_at(user))
      return self.class.set(wait_until: quiet_until).perform_later(membership_id, message_id)
    end

    messages = membership.conversation.messages.live.where(kind: %w[text reminder]).where('id > ?', seen)
                         .where('user_id IS NULL OR user_id <> ?', user.id).order(:id).includes(:user, :attachments).last(20)
    return if messages.empty?

    ChatMailer.unread(user, membership.conversation, messages).deliver_now
    membership.update_column(:emailed_through_message_id, messages.last.id)
  end

  private

  def wants_email?(user)
    return false unless user&.active? && user.mail.present? && user.mail_notification != 'none'

    case user.pref.chat_email
    when 'never' then false
    when 'always' then true
    else !RedmineChat.push? || !RedminePwa::Push.subscribed?(user)
    end
  end
end
