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
    # Sends the reminders that are due: each one becomes a message in its person's Reminders chat, which notifies
    # them like any chat message. Run every few seconds by the Ticker (and by `rake redmine_chat:reminders`).
    module Dispatcher
      def self.run(now = Time.current)
        sent = 0
        ChatReminder.due(now).limit(200).pluck(:id, :due_at).each do |id, due_at|
          # Claim it first, so two processes (or a rake run beside the server) can't both send it
          next unless ChatReminder.where(id: id, status: 'pending', due_at: due_at).update_all(status: 'sending') == 1

          reminder = ChatReminder.find(id)
          deliver(reminder, now)
          sent += 1
        rescue StandardError => e
          Rails.logger.error("redmine_chat: reminder #{id} failed: #{e.class} #{e.message}")
          ChatReminder.where(id: id, status: 'sending').update_all(status: 'pending', due_at: now + 5.minutes)
        end
        sent
      end

      def self.deliver(reminder, now = Time.current)
        person = reminder.user
        unless person && RedmineChat.allowed?(person)
          return reminder.update_columns(status: 'cancelled', updated_at: now)
        end

        conversation = ChatConversation.reminders_for(person)
        conversation.bot_say(text_for(reminder), kind: 'reminder', type: 'due', reminder: reminder,
                                                 urgent: !reminder.for_someone_else?)
        if reminder.recurring? && (next_at = reminder.next_due_at(now))
          reminder.update_columns(status: 'pending', due_at: next_at, updated_at: now)
        else
          reminder.update_columns(status: 'sent', updated_at: now)
        end
      end

      def self.text_for(reminder)
        text = "⏰ #{Bot.quote(reminder.text)}"
        if reminder.for_someone_else?
          text += "\n#{::I18n.t(:text_chat_reminder_from, name: reminder.created_by&.name.to_s)}"
        end
        text
      end
    end
  end
end
