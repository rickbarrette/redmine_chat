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
    # Sets reminders and answers in the Reminders chat. Every reminder set gets a "got it" there (with Cancel), and
    # one set for someone else also tells them in theirs.
    module Bot
      LIST = /\A(?:list|reminders|my reminders|show(?: reminders)?|upcoming|what'?s (?:up|coming|next))[\s.?!]*\z/i
      HELP = /\A(?:help|\?|hi|hello|hey|commands|how)[\s.?!]*\z/i

      class Refused < StandardError; end

      # Someone typed in their Reminders chat
      def self.reply(message)
        conversation = message.conversation
        user = message.user
        text = message.body.to_s.strip
        return list(conversation) if text.match?(LIST)
        return conversation.bot_say(::I18n.t(:text_chat_reminders_hello), type: 'help') if text.match?(HELP)

        result = Reminders.parse(text, user)
        people = recipients(result, user)
        create(user, people, result.text, at: result.at, recurrence: result.recurrence, time_of_day: result.time_of_day)
      rescue Parser::Error => e
        say_error(conversation, ::I18n.t("error_chat_reminder_#{e.key}"))
      rescue Refused => e
        say_error(conversation, e.message)
      end

      def self.say_error(conversation, text)
        conversation.bot_say("#{text}\n\n#{::I18n.t(:text_chat_reminders_examples)}", type: 'error')
      end

      def self.list(conversation)
        owner = conversation.owner
        count = ChatReminder.open.where('user_id = :id OR created_by_id = :id', id: owner.id).count
        text = count.zero? ? ::I18n.t(:text_chat_reminders_none) : ::I18n.t(:text_chat_reminders_list, count: count)
        conversation.bot_say(text, type: 'list')
      end

      # The people a reminder is for: "me", and anyone @mentioned who can chat
      def self.recipients(result, user)
        people = result.me ? [user] : []
        return people if result.logins.empty?

        found = RedmineChat.users.where(login: result.logins).to_a
        missing = result.logins - found.map { |u| u.login.downcase }
        raise Refused, ::I18n.t(:error_chat_reminder_unknown_people, names: missing.map { |l| "@#{l}" }.join(', ')) if missing.any?

        (people + found).uniq
      end

      # Sets a reminder for each person, says so in the setter's Reminders chat, and tells anyone else it's for.
      # Returns the reminders.
      def self.create(creator, people, text, at:, recurrence: nil, time_of_day: nil, issue: nil, chat_message: nil)
        if ChatReminder.open.where(created_by_id: creator.id).count + people.size > MAX_PENDING
          raise Refused, ::I18n.t(:error_chat_reminder_too_many, max: MAX_PENDING)
        end

        zone = Reminders.zone_for(creator)
        reminders = people.map do |person|
          ChatReminder.create!(user: person, created_by: creator, text: text, due_at: at, recurrence: recurrence,
                               time_of_day: time_of_day, time_zone: zone.tzinfo.name, issue: issue,
                               chat_message: chat_message)
        end
        mine = ChatConversation.reminders_for(creator)
        reminders.each do |reminder|
          mine.bot_say(confirmation(reminder, creator), type: 'set', reminder: reminder)
          next unless reminder.for_someone_else?

          ChatConversation.reminders_for(reminder.user)
                          .bot_say(::I18n.t(:text_chat_reminder_set_for_you, name: creator.name,
                                                                             when: reminder.when_text(reminder.user),
                                                                             text: quote(reminder.text)),
                                   kind: 'reminder', type: 'set', reminder: reminder)
        end
        reminders
      end

      def self.confirmation(reminder, creator)
        who = reminder.for_someone_else? ? reminder.user.name : ::I18n.t(:label_chat_reminder_you)
        ::I18n.t(:text_chat_reminder_set, who: who, when: reminder.when_text(creator), text: quote(reminder.text))
      end

      # Bold, without letting the person's text break out of the Markdown around it
      def self.quote(text)
        "**#{text.to_s.gsub(/([\\*_`\[\]<>])/) { "\\#{Regexp.last_match(1)}" }}**"
      end
    end
  end
end
