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
    # Reads what someone typed to the Reminders bot: who it's for, when, how often, and what about. English only.
    #
    #   remind me tomorrow at 8 to call the parts guy
    #   remind @jsmith and @dlopper friday 2pm order tires
    #   in 20 minutes check the oven
    #   every weekday at 7:30 open the shop
    #   remind me to renew the plates on dec 12
    #
    # A time without am/pm is read as a shop day: 7 to 11 is morning, 12 to 6 is afternoon. A time already past
    # today means tomorrow; a day without a time means the default reminder time (plugin settings, 8:00).
    class Parser
      Result = Struct.new(:logins, :me, :at, :recurrence, :time_of_day, :text, keyword_init: true)

      class Error < StandardError
        attr_reader :key

        def initialize(key)
          @key = key
          super(key.to_s)
        end
      end

      DAYS = {
        'sunday' => 0, 'sun' => 0, 'monday' => 1, 'mon' => 1, 'tuesday' => 2, 'tue' => 2, 'tues' => 2,
        'wednesday' => 3, 'wed' => 3, 'thursday' => 4, 'thu' => 4, 'thur' => 4, 'thurs' => 4,
        'friday' => 5, 'fri' => 5, 'saturday' => 6, 'sat' => 6
      }.freeze
      MONTHS = {
        'january' => 1, 'jan' => 1, 'february' => 2, 'feb' => 2, 'march' => 3, 'mar' => 3, 'april' => 4, 'apr' => 4,
        'may' => 5, 'june' => 6, 'jun' => 6, 'july' => 7, 'jul' => 7, 'august' => 8, 'aug' => 8,
        'september' => 9, 'sep' => 9, 'sept' => 9, 'october' => 10, 'oct' => 10, 'november' => 11, 'nov' => 11,
        'december' => 12, 'dec' => 12
      }.freeze
      PARTS_OF_DAY = {
        'morning' => '08:00', 'lunch' => '12:00', 'lunchtime' => '12:00', 'noon' => '12:00', 'midday' => '12:00',
        'afternoon' => '13:00', 'end of day' => '17:00', 'end of the day' => '17:00', 'eod' => '17:00',
        'evening' => '18:00', 'tonight' => '20:00', 'night' => '20:00', 'midnight' => '00:00'
      }.freeze
      UNITS = { 'm' => :minutes, 'min' => :minutes, 'mins' => :minutes, 'minute' => :minutes, 'minutes' => :minutes,
                'h' => :hours, 'hr' => :hours, 'hrs' => :hours, 'hour' => :hours, 'hours' => :hours,
                'd' => :days, 'day' => :days, 'days' => :days, 'w' => :weeks, 'wk' => :weeks, 'wks' => :weeks,
                'week' => :weeks, 'weeks' => :weeks, 'month' => :months, 'months' => :months }.freeze
      MAX_AHEAD = 2.years

      DAY = "(?:#{DAYS.keys.sort_by { |k| -k.length }.join('|')})"
      MONTH = "(?:#{MONTHS.keys.sort_by { |k| -k.length }.join('|')})"
      UNIT = "(?:#{UNITS.keys.sort_by { |k| -k.length }.join('|')})"
      ORD = '(?:st|nd|rd|th)?'
      LOGIN = '@[a-z0-9_\-@.]*[a-z0-9_]'

      # require_text: false reads just a time ("tomorrow at 9"), for reminders whose text comes from elsewhere
      def self.parse(text, zone:, now: Time.current, default_time: '08:00', require_text: true)
        new(text, zone, now, default_time, require_text).parse
      end

      def initialize(text, zone, now, default_time, require_text)
        @require_text = require_text
        @rest = " #{text.to_s.squish} "
        @zone = zone
        @now = now.in_time_zone(zone)
        @default_time = default_time
      end

      def parse
        who = take_who
        recurrence = take_recurrence
        relative = take_relative
        date, strict = take_date
        time, exact = take_time
        part = take_part_of_day unless time
        time ||= part
        text = clean_text(@rest)
        raise Error, :no_text if text.blank? && @require_text

        if recurrence
          time_of_day = time || @recurrence_time || @default_time
          at = Reminders.next_occurrence(recurrence, time_of_day, @zone, @now)
        elsif relative
          at = relative_time(relative, time)
        elsif date || time
          at = absolute_time(date, time, exact, strict)
        else
          raise Error, :no_time
        end
        raise Error, :past if at <= @now
        raise Error, :too_far if at > @now + MAX_AHEAD

        Result.new(logins: who[:logins], me: who[:me], at: at, recurrence: recurrence,
                   time_of_day: recurrence ? time_of_day : nil, text: text)
      end

      private

      # Takes a match out of what's left (so the rest is the reminder's text) and returns its MatchData
      def take(regex)
        match = @rest.match(regex)
        return unless match

        @rest = "#{match.pre_match} #{match.post_match}"
        match
      end

      # "remind me", "remind @bob and @al", "remind me and @bob"; nothing means me
      def take_who
        match = take(/\A\s*(?:please\s+)?(?:can you\s+)?remind\s+((?:(?:me\b|#{LOGIN})(?:\s*,\s*|\s+and\s+|\s*&\s*|\s+)?)*)/i)
        return { me: true, logins: [] } unless match

        targets = match[1].to_s
        logins = targets.scan(/(?<![\w@.])@([a-z0-9_\-@.]*[a-z0-9_])/i).flatten.map(&:downcase).uniq
        me = targets.match?(/\bme\b/i) || logins.empty?
        { me: me, logins: logins }
      end

      def take_recurrence
        if (m = take(/\s(?:every\s*day|each\s+day|daily)(?:\s+at)?(?=\s)/i))
          'daily'
        elsif (m = take(/\s(?:every\s+(?:morning|night|evening))(?=\s)/i))
          @recurrence_time = PARTS_OF_DAY[m[0].strip.split.last.downcase]
          'daily'
        elsif take(/\s(?:every\s+(?:weekday|work\s*day)s?|(?:on\s+)?weekdays)(?=\s)/i)
          'weekdays'
        elsif (m = take(/\s(?:every|each)\s+(#{DAY}s?(?:(?:\s*,\s*|\s+and\s+|\s*&\s*)#{DAY}s?)*)(?=\s)/i))
          days = m[1].scan(/#{DAY}/i).map { |d| DAYS[d.downcase] }.uniq.sort
          "weekly:#{days.join(',')}"
        elsif take(/\s(?:every\s+week|weekly)(?=\s)/i)
          "weekly:#{@now.wday}"
        elsif (m = take(/\s(?:(?:on\s+)?the\s+(\d{1,2})#{ORD}\s+(?:of\s+)?every\s+month|every\s+month\s+on\s+the\s+(\d{1,2})#{ORD}|every\s+(\d{1,2})#{ORD}(?:\s+of\s+the\s+month)?)(?=\s)/i))
          day = (m[1] || m[2] || m[3]).to_i
          raise Error, :bad_date unless day.between?(1, 31)

          "monthly:#{day}"
        elsif take(/\s(?:every\s+month|monthly)(?=\s)/i)
          "monthly:#{@now.day}"
        end
      end

      # "in 20 minutes", "in an hour", "in half an hour", "in 1 hour 30 minutes", "in 2h"
      def take_relative
        if take(/\sin\s+half\s+an?\s+hour(?=\s)/i)
          return 30.minutes
        end

        m = take(/\sin\s+((?:(?:an?|one|\d+(?:\.\d+)?)\s*#{UNIT}(?:\s*,?\s*(?:and\s+)?)?)+)(?=\s)/i)
        return unless m

        m[1].scan(/(an?|one|\d+(?:\.\d+)?)\s*(#{UNIT})/i).sum(0.seconds) do |amount, unit|
          n = amount.match?(/\A(an?|one)\z/i) ? 1 : amount.to_f
          kind = UNITS[unit.downcase]
          kind == :months ? n.round.months : (n * 1.public_send(kind)).seconds
        end
      end

      # A day: today, tomorrow, a weekday, a date. Returns [date, strict]: strict days don't roll to the next one
      # when the time has passed ("today at 8" in the afternoon is an error, not tomorrow).
      def take_date
        today = @now.to_date
        if take(/\s(?:the\s+)?day\s+after\s+tomorrow(?=\s)/i)
          [today + 2, true]
        elsif take(/\s(?:tomorrow|tmrw|tmr|tomorow)(?=\s)/i)
          [today + 1, true]
        elsif take(/\stoday(?=\s)/i)
          [today, true]
        elsif (m = take(/\s(?:on\s+)?(next\s+|this\s+)?(#{DAY})\.?(?=[\s,])/i))
          wday = DAYS[m[2].downcase]
          ahead = (wday - today.wday) % 7
          ahead = 7 if ahead.zero? && m[1].to_s.strip.casecmp?('next')
          [today + ahead, ahead.positive?]
        elsif (m = take(/\s(?:on\s+)?(\d{4})-(\d{1,2})-(\d{1,2})(?=\s)/))
          [build_date(m[1].to_i, m[2].to_i, m[3].to_i), true]
        elsif (m = take(%r{\s(?:on\s+)?(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?(?=[\s,])}))
          [future_date(m[1].to_i, m[2].to_i, m[3]), true]
        elsif (m = take(/\s(?:on\s+)?(#{MONTH})\.?\s+(\d{1,2})#{ORD}(?:,?\s+(\d{4}))?(?=[\s,])/i))
          [future_date(MONTHS[m[1].downcase], m[2].to_i, m[3]), true]
        elsif (m = take(/\s(?:on\s+)?(?:the\s+)?(\d{1,2})#{ORD}\s+(?:of\s+)?(#{MONTH})\.?(?:,?\s+(\d{4}))?(?=[\s,])/i))
          [future_date(MONTHS[m[2].downcase], m[1].to_i, m[3]), true]
        elsif (m = take(/\s(?:on\s+)?the\s+(\d{1,2})(?:st|nd|rd|th)(?=[\s,])/i))
          day = m[1].to_i
          date = build_date(today.year, today.month, day) rescue nil
          date = build_date((today >> 1).year, (today >> 1).month, day) if date.nil? || date < today
          [date, true]
        end
      end

      # A time of day as "HH:MM", and whether am/pm or 24-hour made it exact
      def take_time
        if (m = take(/\s(?:at\s+|@\s*)?(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?|a|p)(?=[\s,.!?])/i))
          hour = m[1].to_i
          raise Error, :bad_time unless hour.between?(1, 12) && m[2].to_i < 60

          pm = m[3].downcase.start_with?('p')
          hour = (hour % 12) + (pm ? 12 : 0)
          [format('%<h>02d:%<m>02d', h: hour, m: m[2].to_i), true]
        elsif (m = take(/\s(?:at\s+|@\s*)?(\d{1,2}):(\d{2})(?=[\s,.!?])/i) || take(/\s(?:at|@)\s*(\d{1,2})()(?=[\s,.!?])/i))
          hour = m[1].to_i
          minute = m[2].to_i
          raise Error, :bad_time unless hour.between?(0, 23) && minute < 60

          exact = hour.zero? || hour > 12 || m[1].start_with?('0')
          hour = shop_hour(hour) unless exact
          [format('%<h>02d:%<m>02d', h: hour, m: minute), exact]
        end
      end

      def take_part_of_day
        keys = PARTS_OF_DAY.keys.sort_by { |k| -k.length }.map { |k| Regexp.escape(k).gsub('\\ ', '\\s+') }
        m = take(/\s(?:(?:at|by|in\s+the|this|at\s+the)\s+)?(#{keys.join("|")})(?=[\s,.!?:;])/i)
        m && PARTS_OF_DAY[m[1].downcase.squish]
      end

      # 7 to 11 is morning, 12 to 6 afternoon
      def shop_hour(hour)
        hour.between?(1, 6) ? hour + 12 : hour
      end

      def relative_time(duration, time)
        at = @now + duration
        return at unless time && duration >= 1.day

        at_time(at.to_date, time)
      end

      def absolute_time(date, time, exact, strict)
        time ||= @default_time
        if date
          at = at_time(date, time)
          return at if at > @now || strict || exact

          return at_time(date + 1, time)
        end

        at = at_time(@now.to_date, time)
        at > @now ? at : at_time(@now.to_date + 1, time)
      end

      def at_time(date, time)
        hour, minute = time.split(':').map(&:to_i)
        @zone.local(date.year, date.month, date.day, hour, minute)
      end

      def build_date(year, month, day)
        Date.new(year, month, day)
      rescue Date::Error
        raise Error, :bad_date
      end

      # month/day this year, or next year once it's gone by
      def future_date(month, day, year)
        if year
          year = year.to_i
          year += 2000 if year < 100
          return build_date(year, month, day)
        end
        date = build_date(@now.year, month, day)
        date < @now.to_date ? build_date(@now.year + 1, month, day) : date
      end

      # What's left is the reminder: without the words that joined it to the time ("to", "that", "about", "on", "at")
      def clean_text(text)
        text = text.squish
        connector = /\A(?:to|that|about|re:?|on|at|by|for|:|-|,)\s+|\A[:,\-]\s*/i
        text = text.sub(connector, '') while text.match?(connector)
        text = text.sub(/\s+(?:on|at|by|for|in|the|and)\z/i, '') while text.match?(/\s+(?:on|at|by|for|in|the|and)\z/i)
        text.sub(/[\s,;:\-]+\z/, '').strip
      end
    end
  end
end
