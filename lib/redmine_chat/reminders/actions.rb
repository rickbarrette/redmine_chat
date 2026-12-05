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
  module Reminders
    # What the bot's buttons do: Snooze, Done and Stop on a reminder that went off (message), Cancel on one
    # waiting to. Every message about the reminder is refreshed in people's open chats afterwards.
    module Actions
      class Refused < StandardError; end

      def self.perform(reminder, action, user, message: nil, snooze: nil, now: Time.current)
        raise Refused, ::I18n.t(:error_chat_reminder_not_yours) unless reminder.manageable_by?(user)

        case action
        when 'cancel' then cancel(reminder, now)
        when 'done' then done(reminder, message, user, now)
        when 'snooze' then snooze(reminder, message, user, snooze, now)
        when 'stop' then stop(reminder, message, now)
        else raise Refused, ::I18n.t(:error_chat_reminder_action)
        end
        refresh(reminder)
        reminder
      end

      def self.cancel(reminder, now)
        raise Refused, ::I18n.t(:error_chat_reminder_closed) unless %w[pending sending].include?(reminder.status)

        reminder.update_columns(status: 'cancelled', updated_at: now)
      end

      # This time is dealt with. A one-time reminder is finished; a repeating one carries on.
      def self.done(reminder, message, user, now)
        mark(message, 'done')
        reminder.update_columns(status: 'done', updated_at: now) unless reminder.recurring?
        return unless reminder.for_someone_else? && user.id == reminder.user_id

        ChatConversation.reminders_for(reminder.created_by)
                        .bot_say(::I18n.t(:text_chat_reminder_finished, name: user.name, text: Bot.quote(reminder.text)),
                                 kind: 'reminder', type: 'finished', reminder: reminder)
      end

      # Again later. A repeating reminder's next time stays as it was: the snooze is a one-time copy.
      def self.snooze(reminder, message, user, choice, now)
        raise Refused, ::I18n.t(:error_chat_reminder_action) unless SNOOZES.include?(choice)

        at = Reminders.snooze_until(choice, user, now: now)
        if reminder.recurring?
          ChatReminder.create!(user: reminder.user, created_by: reminder.created_by, text: reminder.text, due_at: at,
                               time_zone: reminder.time_zone, issue: reminder.issue, chat_message: reminder.chat_message)
        else
          reminder.update_columns(status: 'pending', due_at: at, updated_at: now)
        end
        mark(message, 'snoozed', until: at.iso8601)
      end

      def self.stop(reminder, message, now)
        raise Refused, ::I18n.t(:error_chat_reminder_action) unless reminder.recurring?

        reminder.update_columns(status: 'cancelled', updated_at: now)
        mark(message, 'stopped')
      end

      # What was done with this one message (the reminder going off), kept on it for its buttons
      def self.mark(message, state, extra = {})
        return unless message

        data = (message.bot_data.is_a?(Hash) ? message.bot_data : {}).merge('state' => state).merge(extra.stringify_keys)
        data.delete('until') unless extra.key?(:until)
        message.update_columns(bot_data: data, updated_at: Time.current)
      end

      def self.refresh(reminder)
        ChatMessage.where(reminder_id: reminder.id).includes(:conversation).find_each do |message|
          Notifier.message_changed(message)
        end
      end
    end
  end
end
