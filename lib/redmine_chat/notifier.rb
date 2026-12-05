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
  # Tells members' browsers about changes, and sends push notifications and email for new messages
  module Notifier
    # Someone looking at Redmine on one device sees a popup there; their phone still buzzes after this long if the
    # message is still unread (they walked away from the desk, or it was a different device than they're holding)
    FOCUSED_PUSH_DELAY = 30.seconds

    # A new message: live to every member's open tabs; a push to members not looking at Redmine; and an email
    # later if it's still unread
    def self.message_created(message)
      conversation = message.conversation
      conversation.update_column(:last_message_at, message.created_at)
      json = message.as_json_for(nil)
      mentioned = message.alerted_user_ids
      conversation.memberships.each do |membership|
        if mentioned.include?(membership.user_id)
          membership.update_column(:last_mention_message_id, message.id)
          membership.last_mention_message_id = message.id
        end
        broadcast(membership.user_id, type: 'message', message: json)
        next if membership.user_id == message.user_id || !message.alerts? || !membership.alerts_for?(message)

        schedule_push(membership, message)
        schedule_email(membership, message)
      end
    end

    # Now, or a little later when they're looking at Redmine somewhere (the job skips it if it's been read by then)
    def self.schedule_push(membership, message)
      if Presence.focused?(membership.user_id)
        ChatPushJob.set(wait: FOCUSED_PUSH_DELAY).perform_later(message.id, membership.user_id)
      else
        ChatPushJob.perform_later(message.id, membership.user_id)
      end
    rescue NotImplementedError
      nil # a job queue that can't wait: the popup they're looking at has to do
    end

    # Later, if still unread. Needs a job queue that can wait (Rails' default "async" can; "inline" can't).
    def self.schedule_email(membership, message)
      delay = RedmineChat.email_delay
      ChatUnreadMailJob.set(wait: delay).perform_later(membership.id, message.id) if delay.positive?
    rescue NotImplementedError => e
      Rails.logger.warn("redmine_chat: unread messages can't be emailed with this job queue: #{e.message}")
    end

    # Deleted (or wiped) for everyone
    def self.message_changed(message)
      json = message.as_json_for(nil)
      message.conversation.memberships.each do |membership|
        broadcast(membership.user_id, type: 'message_changed', message: json)
      end
    end

    # Someone came online or went offline: everyone they share a chat with sees their dot change
    def self.presence_changed(user, online)
      payload = { type: 'presence', user_id: user.id, online: online }
      chats = ChatMembership.where(user_id: user.id).select(:conversation_id)
      ChatMembership.where(conversation_id: chats).where.not(user_id: user.id).distinct.pluck(:user_id).each do |id|
        broadcast(id, payload)
      end
    end

    # Someone read up to a message: their other tabs clear the unread count, and others see "Seen"
    def self.read(membership)
      payload = { type: 'read', conversation_id: membership.conversation_id, user_id: membership.user_id,
                  message_id: membership.last_read_message_id }
      membership.conversation.memberships.each { |m| broadcast(m.user_id, payload) }
    end

    # People joined, left, or the chat was renamed: members reload it
    def self.members_changed(conversation, removed: [])
      user_ids = conversation.memberships.map(&:user_id) | removed.map(&:id)
      user_ids.each { |id| broadcast(id, type: 'conversation', conversation_id: conversation.id) }
    end

    def self.broadcast(user_id, payload)
      ChatChannel.broadcast_to("user:#{user_id}", payload)
    end

    # What a phone shows. Encrypted for the device by the push service rules (RFC 8291), so the push service in
    # the middle (Google, Apple, Mozilla) can't read it.
    def self.push_payload(message, user)
      return reminder_push_payload(message, user) if message.bot?

      conversation = message.conversation
      sender = message.user&.name.to_s
      mentioned = message.alerted_user_ids.include?(user.id)
      title, body = if conversation.direct?
                      [sender, message.preview]
                    elsif mentioned
                      [conversation.title_for(user), "#{::I18n.t(:label_chat_mentioned_you, name: sender)}: #{message.preview}"]
                    else
                      [conversation.title_for(user), "#{sender}: #{message.preview}"]
                    end
      {
        title: title,
        body: body,
        url: "#{Redmine::Utils.relative_url_root}/chat/c/#{conversation.id}",
        tag: "redmine-chat-#{conversation.id}",
        conversation_id: conversation.id,
        message_id: message.id,
        unread: ChatMembership.unread_total(user)
      }
    end

    # A reminder: one notification each (they don't replace each other), with Snooze and Done right on it for one
    # that's due. The token lets the service worker press them without a session (see ChatReminderActionsController).
    def self.reminder_push_payload(message, user)
      conversation = message.conversation
      payload = {
        title: "\u23F0 #{::I18n.t(:label_chat_reminder)}",
        body: message.preview.delete_prefix("\u23F0").strip,
        url: "#{Redmine::Utils.relative_url_root}/chat/c/#{conversation.id}",
        tag: "redmine-chat-#{conversation.id}-#{message.id}",
        conversation_id: conversation.id,
        message_id: message.id,
        unread: ChatMembership.unread_total(user)
      }
      if message.bot_type == 'due' && message.reminder&.manageable_by?(user)
        payload[:actions] = [{ action: 'snooze', title: ::I18n.t(:label_chat_reminder_snooze_1h) },
                             { action: 'done', title: ::I18n.t(:label_chat_reminder_done) }]
        payload[:act_url] = "#{Redmine::Utils.relative_url_root}/chat/reminders/notification"
        payload[:token] = RedmineChat::Reminders.action_token(message, user)
      end
      payload
    end
  end
end
