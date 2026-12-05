#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Someone in a conversation, and how far they've read
class ChatMembership < ApplicationRecord
  belongs_to :conversation, class_name: 'ChatConversation', inverse_of: :memberships
  belongs_to :user

  # Moves the read mark forward (never back), so a slow request from another tab can't undo a newer read
  def mark_read!(message_id)
    message_id = message_id.to_i
    return false if message_id <= last_read_message_id

    updated = self.class.where(id: id).where('last_read_message_id < ?', message_id)
                  .update_all(last_read_message_id: message_id, updated_at: Time.current)
    self.last_read_message_id = message_id if updated.positive?
    updated.positive?
  end

  # Unread message counts for a person's conversations, by conversation id
  def self.unread_counts(user, conversation_ids = nil)
    scope = ChatMessage.joins('INNER JOIN chat_memberships ON chat_memberships.conversation_id = chat_messages.conversation_id')
                       .where(chat_memberships: { user_id: user.id })
                       .where('chat_messages.id > chat_memberships.last_read_message_id')
                       .where(deleted_at: nil)
                       .where("(chat_messages.kind = 'text' AND chat_messages.user_id <> ?) OR chat_messages.kind = 'reminder'", user.id)
    scope = scope.where(conversation_id: conversation_ids) if conversation_ids
    scope.group(:conversation_id).count
  end

  # Unread messages in chats that aren't muted: the number on the bubble, the menu and the app icon
  # Muted chats don't count, unless they @mentioned this person since they last read them
  def self.unread_total(user)
    muted = where(user_id: user.id, muted: true).where('last_mention_message_id <= last_read_message_id').pluck(:conversation_id)
    unread_counts(user).except(*muted).values.sum
  end

  def mention_pending?
    last_mention_message_id > last_read_message_id
  end

  # Muted chats stay quiet, except for a message that @mentions this person
  def alerts_for?(message)
    !muted? || last_mention_message_id >= message.id
  end
end
