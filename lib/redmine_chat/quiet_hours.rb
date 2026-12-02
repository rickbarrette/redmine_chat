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
  # A person's quiet hours (My account), in their own time zone: no push notifications then, and missed-message
  # emails wait until they end. A range like 18:00 to 07:00 runs over midnight.
  module QuietHours
    FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/

    def self.range(user)
      from = user.pref.chat_quiet_from
      to = user.pref.chat_quiet_to
      [from, to] if from.present? && to.present? && from != to
    end

    def self.quiet?(user, at = Time.current)
      !!ends_at(user, at)
    end

    # When the quiet hours under way end, or nil when it isn't quiet
    def self.ends_at(user, at = Time.current)
      from, to = range(user)
      return unless from

      local = at.in_time_zone(user.time_zone || Time.zone)
      now = local.strftime('%H:%M')
      inside = from < to ? (now >= from && now < to) : (now >= from || now < to)
      return unless inside

      hour, minute = to.split(':').map(&:to_i)
      ends = local.change(hour: hour, min: minute)
      ends += 1.day if ends <= local
      ends
    end
  end
end
