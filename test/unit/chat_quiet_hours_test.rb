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

class ChatQuietHoursTest < ActiveSupport::TestCase
  include ChatTestHelper
  include ActiveJob::TestHelper
  fixtures(*CHAT_FIXTURES)

  setup do
    setup_chat
    ActionMailer::Base.deliveries.clear
  end
  teardown { teardown_chat }

  def quiet(user, from, to, zone: 'Eastern Time (US & Canada)')
    pref = user.pref
    pref.chat_quiet_from = from
    pref.chat_quiet_to = to
    pref.time_zone = zone
    pref.save!
    user.reload
  end

  def at(local, zone = 'Eastern Time (US & Canada)')
    ActiveSupport::TimeZone[zone].parse(local)
  end

  def test_ranges_in_the_persons_time_zone
    user = quiet(dlopper, '18:00', '07:00')
    assert RedmineChat::QuietHours.quiet?(user, at('2026-12-01 22:30'))
    assert RedmineChat::QuietHours.quiet?(user, at('2026-12-02 06:59'))
    assert_not RedmineChat::QuietHours.quiet?(user, at('2026-12-02 07:00'))
    assert_not RedmineChat::QuietHours.quiet?(user, at('2026-12-02 12:00'))
    assert_equal at('2026-12-02 07:00'), RedmineChat::QuietHours.ends_at(user, at('2026-12-01 22:30'))

    day = quiet(dlopper, '12:00', '13:00')
    assert RedmineChat::QuietHours.quiet?(day, at('2026-12-02 12:30'))
    assert_not RedmineChat::QuietHours.quiet?(day, at('2026-12-02 13:30'))
  end

  def test_none_unless_both_are_set_and_valid
    assert_not RedmineChat::QuietHours.quiet?(quiet(dlopper, '', '07:00'), at('2026-12-02 06:00'))
    user = quiet(dlopper, '25:00', '07:00')
    assert_equal '', user.pref.chat_quiet_from, 'nonsense is not kept'
  end

  def test_no_push_during_quiet_hours
    user = quiet(dlopper, '00:00', '23:59')
    message = say(direct_chat, jsmith, 'late night')
    user.chat_push_subscriptions.create!(endpoint: 'https://push.example.com/a', endpoint_digest: ChatPushSubscription.digest('https://push.example.com/a'), p256dh: 'k', auth: 'a')
    WebPush.expects(:payload_send).never
    ChatPushJob.perform_now(message.id, 3)
  end

  def test_email_waits_until_quiet_hours_end
    user = quiet(dlopper, '00:00', '23:59')
    user.pref.update!(chat_email: 'always')
    message = say(direct_chat, jsmith, 'late night')
    membership = message.conversation.membership_for(user)
    ChatUnreadMailJob.perform_now(membership.id, message.id)
    assert_empty ActionMailer::Base.deliveries
    assert_enqueued_with(job: ChatUnreadMailJob, args: [membership.id, message.id])
  end
end
