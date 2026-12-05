#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A reminder from the Reminders bot: for someone (user), set by them or by someone else (created_by), due at a time,
# maybe repeating, maybe about an issue or a chat message. Its text is encrypted like chat messages.
class ChatReminder < ApplicationRecord
  STATUSES = %w[pending sending sent done cancelled].freeze

  belongs_to :user
  belongs_to :created_by, class_name: 'User'
  belongs_to :issue, optional: true
  belongs_to :chat_message, class_name: 'ChatMessage', optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :due_at, presence: true
  validates :time_of_day, format: { with: RedmineChat::QuietHours::FORMAT }, allow_nil: true
  validate :text_present
  validate :recurrence_valid

  scope :pending, -> { where(status: 'pending') }
  scope :open, -> { where(status: %w[pending sending sent]) }
  scope :due, ->(now = Time.current) { pending.where(due_at: ..now).order(:due_at) }

  def text
    return @text if defined?(@text)

    @text = text_ciphertext && RedmineChat::Crypto.decrypt(text_ciphertext)
  end

  def text=(value)
    @text = value.to_s.squish.truncate(RedmineChat::Reminders::MAX_TEXT)
    self.text_ciphertext = RedmineChat::Crypto.encrypt(@text)
  end

  def recurring?
    recurrence.present?
  end

  def zone
    ActiveSupport::TimeZone[time_zone.to_s] || RedmineChat::Reminders.zone_for(created_by)
  end

  def for_someone_else?
    user_id != created_by_id
  end

  def pending?
    status == 'pending'
  end

  # Who may cancel, snooze or finish it: the person it's for, and the person who set it
  def manageable_by?(someone)
    someone && [user_id, created_by_id].include?(someone.id)
  end

  # The next time after this one, for a repeating reminder
  def next_due_at(after = Time.current)
    RedmineChat::Reminders.next_occurrence(recurrence, time_of_day, zone, [after, due_at].max)
  end

  # "tomorrow at 8:00 AM", or "every weekday at 7:30 AM (next: Monday at 7:30 AM)", for someone to read
  def when_text(viewer)
    next_time = RedmineChat::Reminders.when_text(due_at, viewer)
    return next_time unless recurring?

    "#{RedmineChat::Reminders.recurrence_text(recurrence, time_of_day)} (#{::I18n.t(:label_chat_reminder_next, time: next_time)})"
  end

  # What the bot's buttons need about it
  def as_json_for(viewer)
    {
      id: id,
      text: text.to_s,
      status: status,
      due_at: due_at&.iso8601,
      when: when_text(viewer),
      recurring: recurring?,
      issue_id: issue_id,
      user_id: user_id,
      user_name: user&.name.to_s,
      created_by_id: created_by_id,
      created_by_name: created_by&.name.to_s,
      manageable: manageable_by?(viewer)
    }
  end

  private

  def text_present
    errors.add(:base, ::I18n.t(:error_chat_reminder_no_text)) if text.blank?
  end

  def recurrence_valid
    return if RedmineChat::Reminders.valid_recurrence?(recurrence) && (!recurring? || time_of_day.present?)

    errors.add(:recurrence, :invalid)
  end
end
