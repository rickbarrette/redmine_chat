#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A message. The text is stored encrypted (RedmineChat::Crypto). A secret message is never shown in lists,
# notifications or email: each person taps Reveal to see it (which is logged), and it is wiped, files and all,
# when its lifetime is up.
class ChatMessage < ApplicationRecord
  include Redmine::I18n

  # text: a person's message; system: someone joined, left or renamed the chat; reminder and bot: from the
  # Reminders bot (no sender), a due reminder or news about one (alerts), or an answer to what the person typed
  KINDS = %w[text system reminder bot].freeze
  MAX_LENGTH = 10_000
  EDIT_WINDOW = 15.minutes

  belongs_to :conversation, class_name: 'ChatConversation', inverse_of: :messages
  belongs_to :user, optional: true
  belongs_to :reminder, class_name: 'ChatReminder', optional: true
  belongs_to :reply_to, class_name: 'ChatMessage', optional: true
  has_many :attachments, as: :container, dependent: :destroy
  has_many :reveals, class_name: 'ChatSecretReveal', foreign_key: :message_id, inverse_of: :message,
                     dependent: :delete_all
  has_many :reactions, class_name: 'ChatReaction', foreign_key: :message_id, inverse_of: :message,
                       dependent: :delete_all

  validates :kind, inclusion: { in: KINDS }
  validates :user, presence: true, unless: :bot?
  validate :has_text_or_files
  validate :reply_in_same_chat

  serialize :bot_data, coder: JSON

  before_create :set_expiry
  after_create_commit :notify

  scope :live, -> { where(deleted_at: nil) }
  scope :expired_secrets, -> { where(secret: true).where(expires_at: ..Time.current).where.not(body_ciphertext: nil) }

  # Wipes secret messages past their lifetime. Returns how many.
  def self.purge_expired
    count = 0
    expired_secrets.find_each do |message|
      message.wipe!
      count += 1
    end
    count
  end

  def body
    return @body if defined?(@body)

    @body = body_ciphertext && RedmineChat::Crypto.decrypt(body_ciphertext)
  end

  def body=(text)
    @body = text.to_s
    @html = nil
    @mentions = nil
    self.body_ciphertext = RedmineChat::Crypto.encrypt(@body)
  end

  # Files uploaded with /chat/uploads, by their tokens (only the sender's own, not yet used)
  def attach_tokens(tokens, user)
    Array(tokens).compact_blank.uniq.first(20).each do |token|
      attachment = Attachment.find_by_token(token)
      next unless attachment && attachment.author_id == user.id && attachment.container_id.nil?

      attachments << attachment
    end
  end

  def deleted?
    deleted_at.present?
  end

  def expired?
    secret? && expires_at.present? && expires_at <= Time.current
  end

  def revealed_by?(user)
    return false unless user

    reveals.loaded? ? reveals.any? { |r| r.user_id == user.id } : reveals.exists?(user_id: user.id)
  end

  def reveal!(user)
    reveals.create!(user: user, created_at: Time.current)
  end

  # Clears a secret message at the end of its lifetime
  def wipe!
    attachments.destroy_all
    update_columns(body_ciphertext: nil, updated_at: Time.current)
    @body = nil
    @html = nil
  end

  # Deletes a message for everyone (the sender's own), leaving "message deleted" in its place
  def delete_for_everyone!
    attachments.destroy_all
    reactions.delete_all
    update_columns(body_ciphertext: nil, deleted_at: Time.current, updated_at: Time.current)
    @body = nil
    @html = nil
    RedmineChat::Notifier.message_changed(self)
  end

  # Redmine's attachment pages ask the container who may see its files
  def attachments_visible?(user = User.current)
    return false unless conversation.member?(user) && !deleted?
    return true unless secret?

    !expired? && revealed_by?(user)
  end

  def attachments_editable?(_user = User.current)
    false
  end

  def attachments_deletable?(_user = User.current)
    false
  end

  def project
    nil
  end

  def text?
    kind == 'text'
  end

  # From the Reminders bot
  def bot?
    kind == 'reminder' || kind == 'bot'
  end

  # Push, popup, unread count and email: people's messages, and the bot's reminders
  def alerts?
    text? || kind == 'reminder'
  end

  def bot_type
    bot_data.is_a?(Hash) ? bot_data['type'] : nil
  end

  # A reminder the person set for themselves goes off even in their quiet hours: they picked the time
  def urgent?
    kind == 'reminder' && bot_data.is_a?(Hash) && bot_data['urgent'] == true
  end

  def sender_name
    bot? ? l(:label_chat_reminders) : user&.name.to_s
  end

  # The text formatted as Markdown (safe HTML), with @mentions of members highlighted
  def html
    @html ||= RedmineChat::Markdown.to_html(body, mentions: members_by_login)
  end

  # Chat members this message @mentions: the ones highlighted in its formatted text, so not inside code or links
  def mentions
    return [] unless text? && body.present?

    @mentions ||= begin
      ids = html.scan(/class="chat-mention" data-user-id="(\d+)"/).flatten.map(&:to_i).uniq
      members_by_login.values.select { |u| ids.include?(u.id) }.sort_by { |u| ids.index(u.id) }
    end
  end

  # Mentions that alert people: not in secret messages (that would say something about one before it's opened),
  # and not the sender
  def alerted_user_ids
    secret? ? [] : mentions.map(&:id) - [user_id]
  end

  # One line for chat lists, notifications and email. Secrets never show their text.
  def preview
    return "\u{1F512} #{l(:label_chat_secret_message)}" if secret?

    text = text? || bot? ? RedmineChat::Markdown.to_text(body, mentions: members_by_login) : body.to_s.squish
    if text.blank? && attachments.any?
      text = if attachments.all? { |a| a.content_type.to_s.start_with?('audio/') }
               "\u{1F3A4} #{l(:label_chat_voice_message)}"
             else
               "\u{1F4CE} #{attachments.map(&:filename).join(', ')}"
             end
    end
    text.truncate(120)
  end

  # What a member's browser gets. Secret text and files are only included for someone who revealed it and asked
  # (reveal: true); broadcasts and lists never have them.
  def as_json_for(viewer, preview: false, reveal: false)
    open = !deleted? && (!secret? || (reveal && !expired? && revealed_by?(viewer)))
    json = {
      id: id,
      conversation_id: conversation_id,
      user_id: user_id,
      user_name: sender_name,
      kind: kind,
      created_at: created_at&.iso8601,
      secret: secret?,
      deleted: deleted?,
      expired: secret? && (expired? || body_ciphertext.nil?) && !deleted?
    }
    if preview
      json[:body] = deleted? ? '' : self.preview
      return json
    end

    if secret?
      json[:expires_at] = expires_at&.iso8601
      json[:seen_by] = reveals.map { |r| r.user&.name }.compact.uniq
    end
    json[:revealed] = open if secret?
    json[:body] = open ? body.to_s : nil
    if open && (text? || bot?)
      json[:html] = html
      json[:preview] = self.preview
      json[:mentions] = mentions.map(&:id)
    end
    json[:attachment_count] = attachments.size if secret? && !open
    json[:attachments] = open ? attachments.map { |a| attachment_json(a) } : []
    json[:reactions] = deleted? ? [] : reactions_json
    json[:reply_to] = reply_json if reply_to && !deleted?
    json[:edited] = edited_at.present? && !deleted?
    json[:bot] = bot_json if bot?
    json
  end

  # The sender can change a text message's words for a while after sending it (not a secret one)
  def editable_by?(user)
    user && user_id == user.id && text? && !secret? && !deleted? && created_at > EDIT_WINDOW.ago
  end

  def edit!(text)
    self.body = text.to_s.strip
    self.edited_at = Time.current
    save
  end

  # Adds a person's reaction, or takes it away if they'd already given that one
  def toggle_reaction!(user, emoji)
    existing = reactions.find_by(user_id: user.id, emoji: emoji)
    if existing
      existing.destroy
    else
      reactions.create!(user: user, emoji: emoji)
    end
    reactions.reset
  rescue ActiveRecord::RecordNotUnique
    reactions.reset
  end

  private

  # What the bot's buttons need: what kind of message, what was done with it, and the reminder(s), as the owner of
  # the Reminders chat sees them (the same for every broadcast: that chat has one member)
  def bot_json
    data = bot_data.is_a?(Hash) ? bot_data : {}
    owner = conversation&.owner
    json = { type: data['type'], state: data['state'], until: data['until'] }
    if reminder
      json[:reminder] = reminder.as_json_for(owner)
      json[:reminder][:snooze_until_text] = RedmineChat::Reminders.when_text(Time.zone.parse(data['until']), owner) if data['until']
      if (about = reminder.chat_message) && about.conversation&.member?(owner)
        json[:about] = { conversation_id: about.conversation_id, message_id: about.id }
      end
    end
    if data['type'] == 'list' && owner
      json[:reminders] = ChatReminder.open.where('user_id = :id OR created_by_id = :id', id: owner.id)
                                     .includes(:user, :created_by).order(:due_at).limit(50).map { |r| r.as_json_for(owner) }
    end
    json
  end

  def members_by_login
    @members_by_login ||= conversation ? conversation.memberships.includes(:user).filter_map(&:user).index_by { |u| u.login.downcase } : {}
  end

  # What the reply quotes: who and a line of it, never a secret's text
  def reply_json
    quoted = reply_to
    text = if quoted.deleted? then l(:label_chat_deleted)
           elsif quoted.kind == 'system' then quoted.body.to_s.truncate(120)
           else quoted.preview
           end
    { id: quoted.id, user_id: quoted.user_id, user_name: quoted.sender_name, preview: text }
  end

  def reply_in_same_chat
    errors.add(:base, l(:error_chat_reply)) if reply_to && reply_to.conversation_id != conversation_id
  end

  def has_text_or_files
    errors.add(:base, l(:error_chat_empty)) if body.blank? && attachments.empty?
    errors.add(:base, l(:error_chat_too_long, max: MAX_LENGTH)) if body.to_s.length > MAX_LENGTH
  end

  def set_expiry
    self.expires_at = Time.current + RedmineChat.secret_lifetime if secret?
  end

  def notify
    RedmineChat::Notifier.message_created(self)
  end

  # One entry per emoji, in the order they were first given
  def reactions_json
    reactions.sort_by { |r| [r.created_at, r.id] }.group_by(&:emoji).map do |emoji, list|
      { emoji: emoji, user_ids: list.map(&:user_id), names: list.map { |r| r.user&.name.to_s } }
    end
  end

  def attachment_json(attachment)
    root = Redmine::Utils.relative_url_root
    name = ERB::Util.url_encode(attachment.filename)
    {
      id: attachment.id,
      filename: attachment.filename,
      filesize: attachment.filesize,
      content_type: attachment.content_type,
      image: attachment.image?,
      url: "#{root}/attachments/download/#{attachment.id}/#{name}",
      thumbnail_url: attachment.thumbnailable? ? "#{root}/attachments/thumbnail/#{attachment.id}/400" : nil
    }
  end
end
