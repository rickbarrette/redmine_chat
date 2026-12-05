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
  # The Reminders bot: each person's own "Reminders" chat, where they type reminders in plain words (Parser), and
  # where due reminders arrive like any chat message, with push, popups, email and Snooze/Done buttons.
  module Reminders
    # Snooze buttons (and the notification's Snooze action, '1h')
    SNOOZES = %w[10m 1h 3h tomorrow].freeze
    # Per person, so a runaway script can't fill the table
    MAX_PENDING = 200
    MAX_TEXT = 500

    # Signed for one person and one reminder message: the notification's Snooze and Done buttons send it back
    def self.action_token(message, user)
      verifier.generate({ 'm' => message.id, 'u' => user.id }, purpose: :reminder_action, expires_in: 30.days)
    end

    def self.verify_action_token(token)
      verifier.verified(token.to_s, purpose: :reminder_action)
    end

    def self.verifier
      Rails.application.message_verifier('redmine_chat_reminders')
    end

    def self.default_time
      time = RedmineChat.settings['reminder_time'].to_s
      time.match?(QuietHours::FORMAT) ? time : '08:00'
    end

    def self.zone_for(user)
      user&.time_zone || Time.zone
    end

    # Parses what someone typed, in their time zone
    def self.parse(text, user, now: Time.current, require_text: true)
      Parser.parse(text, zone: zone_for(user), now: now, default_time: default_time, require_text: require_text)
    end

    # When a snooze button sends it back
    def self.snooze_until(choice, user, now: Time.current)
      case choice
      when '10m' then now + 10.minutes
      when '1h' then now + 1.hour
      when '3h' then now + 3.hours
      when 'tomorrow'
        zone = zone_for(user)
        date = now.in_time_zone(zone).to_date + 1
        hour, minute = default_time.split(':').map(&:to_i)
        zone.local(date.year, date.month, date.day, hour, minute)
      end
    end

    # The first time after `after` that a repeating reminder is due. Recurrence is daily, weekdays, weekly:1,4
    # (days of the week, Sunday 0) or monthly:15 (a day that doesn't exist this month means its last day).
    def self.next_occurrence(recurrence, time_of_day, zone, after)
      hour, minute = time_of_day.split(':').map(&:to_i)
      date = after.in_time_zone(zone).to_date
      400.times do
        if occurs_on?(recurrence, date)
          at = zone.local(date.year, date.month, date.day, hour, minute)
          return at if at > after
        end
        date += 1
      end
      nil
    end

    def self.occurs_on?(recurrence, date)
      kind, arg = recurrence.to_s.split(':', 2)
      case kind
      when 'daily' then true
      when 'weekdays' then date.wday.between?(1, 5)
      when 'weekly' then arg.to_s.split(',').map(&:to_i).include?(date.wday)
      when 'monthly' then date.day == [arg.to_i, date.end_of_month.day].min
      else false
      end
    end

    def self.valid_recurrence?(recurrence)
      recurrence.blank? || recurrence.to_s.match?(/\A(daily|weekdays|weekly:[0-6](,[0-6])*|monthly:([1-9]|[12]\d|3[01]))\z/)
    end

    # "today at 3:00 PM", "tomorrow at 8:00 AM", "Friday at 9:00 AM", "Dec 12 at 8:00 AM", in the person's time zone
    def self.when_text(time, user, now: Time.current)
      zone = zone_for(user)
      local = time.in_time_zone(zone)
      today = now.in_time_zone(zone).to_date
      days = (local.to_date - today).to_i
      clock = clock_text(local)
      key, day = if days.zero? then [:label_chat_reminder_at_today, nil]
                 elsif days == 1 then [:label_chat_reminder_at_tomorrow, nil]
                 elsif days.between?(2, 6) then [:label_chat_reminder_at_day, ::I18n.t('date.day_names')[local.wday]]
                 else [:label_chat_reminder_at_day, date_text(local, today)]
                 end
      ::I18n.t(key, day: day, time: clock)
    end

    # "every day at 7:30 AM", "every weekday at ...", "every Monday and Thursday at ...", "on the 1st of every month at ..."
    def self.recurrence_text(recurrence, time_of_day)
      hour, minute = time_of_day.to_s.split(':').map(&:to_i)
      clock = clock_text(Time.utc(2000, 1, 1, hour.to_i, minute.to_i))
      kind, arg = recurrence.to_s.split(':', 2)
      case kind
      when 'daily' then ::I18n.t(:label_chat_reminder_every_day, time: clock)
      when 'weekdays' then ::I18n.t(:label_chat_reminder_every_weekday, time: clock)
      when 'weekly'
        names = arg.to_s.split(',').map { |d| ::I18n.t('date.day_names')[d.to_i] }
        ::I18n.t(:label_chat_reminder_every_week, days: names.to_sentence(locale: :en), time: clock)
      when 'monthly' then ::I18n.t(:label_chat_reminder_every_month, day: arg.to_i.ordinalize, time: clock)
      else ''
      end
    end

    def self.clock_text(time)
      format = Setting.time_format.presence || '%-l:%M %p'
      time.strftime(format).strip
    end

    def self.date_text(local, today)
      month = ::I18n.t('date.abbr_month_names')[local.month]
      text = "#{month} #{local.day}"
      local.year == today.year ? text : "#{text}, #{local.year}"
    end
  end
end
