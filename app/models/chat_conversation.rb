#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A direct message between two people, or a group chat. Only its members can see it, admins included.
class ChatConversation < ApplicationRecord
  include Redmine::I18n

  KINDS = %w[direct group reminders].freeze

  belongs_to :issue, optional: true
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :memberships, class_name: 'ChatMembership', foreign_key: :conversation_id, inverse_of: :conversation,
                         dependent: :delete_all
  has_many :users, through: :memberships
  has_many :messages, class_name: 'ChatMessage', foreign_key: :conversation_id, inverse_of: :conversation,
                      dependent: :destroy

  validates :kind, inclusion: { in: KINDS }
  validates :name, length: { maximum: 100 }

  scope :visible_to, ->(user) { where(id: ChatMembership.where(user_id: user.id).select(:conversation_id)) }

  # The direct conversation between two people, made the first time either opens it
  def self.direct_between(user, other)
    key = [user.id, other.id].sort.join(':')
    find_by(direct_key: key) || transaction do
      conversation = create!(kind: 'direct', direct_key: key, created_by: user)
      [user, other].uniq.each { |u| conversation.memberships.create!(user: u) }
      conversation
    end
  rescue ActiveRecord::RecordNotUnique
    find_by!(direct_key: key)
  end

  def self.create_group(creator, others, name: nil, issue: nil)
    transaction do
      conversation = create!(kind: 'group', name: name.to_s.strip.presence&.truncate(100), issue: issue,
                             created_by: creator)
      ([creator] + others).uniq.each { |u| conversation.memberships.create!(user: u) }
      conversation
    end
  end

  # Someone's chat with the Reminders bot, made the first time their chat list loads, with a hello that shows
  # what to type
  def self.reminders_for(user)
    key = "reminders:#{user.id}"
    find_by(direct_key: key) || transaction do
      conversation = create!(kind: 'reminders', direct_key: key, created_by: user)
      conversation.memberships.create!(user: user)
      conversation.bot_say(::I18n.t(:text_chat_reminders_hello), type: 'help')
      conversation
    end
  rescue ActiveRecord::RecordNotUnique
    find_by!(direct_key: key)
  end

  # The issue's group chat ("Discuss"). The first one starts it with the assignee; anyone after that joins it.
  def self.for_issue(issue, user)
    conversation = where(issue_id: issue.id, kind: 'group').order(:id).first
    if conversation
      conversation.add_members([user], by: user)
      return conversation
    end

    assignee = issue.assigned_to
    others = [assignee].select { |u| u.is_a?(User) && RedmineChat.allowed?(u) && issue.visible?(u) }
    create_group(user, others, name: "##{issue.id} #{issue.subject}", issue: issue)
  end

  def direct?
    kind == 'direct'
  end

  def group?
    kind == 'group'
  end

  def reminders?
    kind == 'reminders'
  end

  # The person whose Reminders chat this is
  def owner
    memberships.first&.user if reminders?
  end

  # A message from the Reminders bot: kind 'reminder' alerts like a chat message (push, popup, unread), kind 'bot'
  # (answers to what the person typed) doesn't
  def bot_say(text, kind: 'bot', reminder: nil, **data)
    messages.create!(user: nil, kind: kind, body: text, reminder: reminder, bot_data: data.stringify_keys)
  end

  def member?(user)
    user.present? && memberships.any? { |m| m.user_id == user.id }
  end

  def membership_for(user)
    memberships.detect { |m| m.user_id == user.id }
  end

  def title_for(user)
    return l(:label_chat_reminders) if reminders?
    return name if name.present?

    others = memberships.map(&:user).compact.reject { |u| u.id == user.id }.map(&:name).sort
    others.any? ? others.join(', ') : user.name
  end

  # Adds people to a group chat. New members can read what was said before, but it doesn't count as unread.
  def add_members(new_users, by:)
    added = new_users.uniq.reject { |u| member?(u) }
    return [] if added.empty? || !group?

    transaction do
      read_up_to = messages.maximum(:id).to_i
      added.each { |u| memberships.create!(user: u, last_read_message_id: read_up_to) }
      text = if added == [by]
               l(:text_chat_joined, name: by.name)
             else
               l(:text_chat_added, name: by.name, names: added.map(&:name).join(', '))
             end
      messages.create!(user: by, kind: 'system', body: text)
    end
    memberships.reset
    RedmineChat::Notifier.members_changed(self)
    added
  end

  def leave(user)
    membership = membership_for(user)
    return unless membership && group?

    membership.destroy
    memberships.reset
    if memberships.empty?
      destroy
    else
      messages.create!(user: user, kind: 'system', body: l(:text_chat_left, name: user.name))
    end
    RedmineChat::Notifier.members_changed(self, removed: [user])
  end

  def rename(name, by:)
    return false unless group?

    self.name = name.to_s.strip.truncate(100).presence
    return false unless save

    messages.create!(user: by, kind: 'system',
                     body: name.present? ? l(:text_chat_renamed, name: by.name, title: self.name) : l(:text_chat_name_cleared, name: by.name))
    RedmineChat::Notifier.members_changed(self)
    true
  end

  # What a member's chat list and thread header show
  def as_json_for(user, unread: nil, last_message: nil)
    membership = membership_for(user)
    {
      id: id,
      kind: kind,
      title: title_for(user),
      name: name,
      issue_id: issue_id,
      muted: membership&.muted || false,
      mentioned: membership&.mention_pending? || false,
      unread: unread,
      last_message_at: (last_message_at || created_at)&.iso8601,
      last_message: last_message && last_message.as_json_for(user, preview: true),
      members: memberships.sort_by { |m| m.user&.name.to_s }.map do |m|
        { id: m.user_id, name: m.user&.name.to_s, login: m.user&.login.to_s, last_read_message_id: m.last_read_message_id }
      end
    }
  end
end
