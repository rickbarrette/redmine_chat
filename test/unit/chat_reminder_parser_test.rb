#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

require File.expand_path('../test_helper', __dir__)

class ChatReminderParserTest < ActiveSupport::TestCase
  ZONE = ActiveSupport::TimeZone['Eastern Time (US & Canada)']
  # Thursday 3 December 2026, 10:00 in the morning
  NOW = ZONE.local(2026, 12, 3, 10, 0)

  def parse(text, now: NOW, **options)
    RedmineChat::Reminders::Parser.parse(text, zone: ZONE, now: now, default_time: '08:00', **options)
  end

  def at(month, day, hour, minute = 0, year: 2026)
    ZONE.local(year, month, day, hour, minute)
  end

  def assert_reminder(text, time, words, recurrence: nil)
    result = parse(text)
    assert_equal time, result.at, "time for #{text.inspect}"
    assert_equal words, result.text, "text for #{text.inspect}"
    if recurrence
      assert_equal recurrence, result.recurrence, "recurrence for #{text.inspect}"
    else
      assert_nil result.recurrence, "recurrence for #{text.inspect}"
    end
    result
  end

  def test_days_and_times
    assert_reminder 'remind me tomorrow at 8 to call the parts guy', at(12, 4, 8), 'call the parts guy'
    assert_reminder 'remind me to call the parts guy tomorrow at 8am', at(12, 4, 8), 'call the parts guy'
    assert_reminder 'tomorrow 3:30pm pick up Mike', at(12, 4, 15, 30), 'pick up Mike'
    assert_reminder 'remind me at 2 to move the truck', at(12, 3, 14), 'move the truck'
    assert_reminder 'at 9 order oil', at(12, 4, 9), 'order oil'
    assert_reminder 'at 11 order oil', at(12, 3, 11), 'order oil'
    assert_reminder 'at 17:45 lock the gate', at(12, 3, 17, 45), 'lock the gate'
    assert_reminder 'friday 2pm order tires', at(12, 4, 14), 'order tires'
    assert_reminder 'remind me on monday to send the invoice', at(12, 7, 8), 'send the invoice'
    assert_reminder 'next thursday at noon lunch with Sam', at(12, 10, 12), 'lunch with Sam'
    assert_reminder 'thursday at 3 call back', at(12, 3, 15), 'call back'
    assert_reminder 'renew the plates on dec 12', at(12, 12, 8), 'renew the plates'
    assert_reminder 'remind me january 5th at 10 to file taxes', at(1, 5, 10, year: 2027), 'file taxes'
    assert_reminder '12/24 wrap gifts', at(12, 24, 8), 'wrap gifts'
    assert_reminder 'on the 15th pay rent', at(12, 15, 8), 'pay rent'
    assert_reminder 'tonight take out the trash', at(12, 3, 20), 'take out the trash'
    assert_reminder 'tomorrow morning check the welder', at(12, 4, 8), 'check the welder'
    assert_reminder 'this afternoon test drive the jeep', at(12, 3, 13), 'test drive the jeep'
    assert_reminder 'end of day: clean the bay', at(12, 3, 17), 'clean the bay'
  end

  def test_relative_times
    assert_reminder 'in 20 minutes check the oven', NOW + 20.minutes, 'check the oven'
    assert_reminder 'remind me in an hour to call Bob', NOW + 1.hour, 'call Bob'
    assert_reminder 'in half an hour flip the parts', NOW + 30.minutes, 'flip the parts'
    assert_reminder 'in 1 hour 30 minutes move the car', NOW + 90.minutes, 'move the car'
    assert_reminder 'in 2h start the paint', NOW + 2.hours, 'start the paint'
    assert_reminder 'in 3 days follow up on the quote', NOW + 3.days, 'follow up on the quote'
    assert_reminder 'in 2 days at 9am follow up', at(12, 5, 9), 'follow up'
  end

  def test_repeating
    assert_reminder 'every weekday at 7:30 open the shop', at(12, 4, 7, 30), 'open the shop', recurrence: 'weekdays'
    assert_reminder 'every day at 4pm sweep up', at(12, 3, 16), 'sweep up', recurrence: 'daily'
    assert_reminder 'every monday and thursday at 9 order supplies', at(12, 7, 9), 'order supplies', recurrence: 'weekly:1,4'
    assert_reminder 'every month on the 1st pay the lease', at(1, 1, 8, year: 2027), 'pay the lease', recurrence: 'monthly:1'
    assert_reminder 'every morning check email', at(12, 4, 8), 'check email', recurrence: 'daily'
    result = parse('every friday at 3 timesheets')
    assert_equal '15:00', result.time_of_day
    assert_equal 'weekly:5', result.recurrence
  end

  def test_who
    result = parse('remind @jsmith and @dlopper friday 2pm order tires')
    assert_equal %w[jsmith dlopper], result.logins
    assert_not result.me
    assert_equal 'order tires', result.text
    result = parse('remind me and @Jsmith in 1 hour call Bob')
    assert result.me
    assert_equal %w[jsmith], result.logins
    assert parse('in 5 min stretch').me
    assert_equal 'meet the inspector', parse('remind me tomorrow to meet the inspector').text
  end

  def test_numbers_in_the_text_stay_put
    assert_reminder 'tomorrow order 4 tires for #123', at(12, 4, 8), 'order 4 tires for #123'
  end

  def test_errors
    { 'call the parts guy' => :no_time, 'tomorrow at 8' => :no_text, 'today at 8am open up' => :past,
      'at 25:00 x' => :bad_time, 'feb 30 x' => :bad_date }.each do |text, key|
      error = assert_raises(RedmineChat::Reminders::Parser::Error, text) { parse(text) }
      assert_equal key, error.key, text
    end
  end

  def test_a_time_alone_without_text_when_asked
    assert_equal at(12, 4, 9), parse('tomorrow at 9', require_text: false).at
    assert_equal NOW + 1.hour, parse('in 1 hour', require_text: false).at
  end

  def test_next_occurrence_uses_the_last_day_of_short_months
    jan31 = ZONE.local(2027, 1, 31, 9, 0)
    assert_equal ZONE.local(2027, 2, 28, 8, 0), RedmineChat::Reminders.next_occurrence('monthly:31', '08:00', ZONE, jan31)
  end
end
