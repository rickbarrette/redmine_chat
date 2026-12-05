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

class ChatNotificationsTest < ActiveSupport::TestCase
  include ChatTestHelper
  include ActiveJob::TestHelper
  include ActionCable::TestHelper
  fixtures(*CHAT_FIXTURES)

  setup do
    setup_chat
    ActionMailer::Base.deliveries.clear
  end
  teardown { teardown_chat }

  def test_new_message_goes_live_to_every_member_and_pushes_to_others
    chat = direct_chat
    assert_broadcasts(ChatChannel.broadcasting_for('user:3'), 1) do
      assert_broadcasts(ChatChannel.broadcasting_for('user:2'), 1) do
        say(chat, jsmith, 'hi')
      end
    end
    assert_enqueued_jobs 1, only: ChatPushJob
    assert_enqueued_with(job: ChatPushJob, args: [chat.messages.last.id, 3])
    assert_enqueued_jobs 1, only: ChatUnreadMailJob
  end

  def test_secret_text_is_not_broadcast
    chat = direct_chat
    say(chat, jsmith, 'alarm 9911', secret: true)
    assert_not_includes broadcasts(ChatChannel.broadcasting_for('user:3')).join, '9911'
  end

  def test_push_waits_for_someone_looking_at_redmine_and_none_when_muted
    chat = direct_chat
    RedmineChat::Presence.focus(3, 'tab')
    freeze_time do
      say(chat, jsmith, 'hi')
      assert_enqueued_with(job: ChatPushJob, args: [chat.messages.last.id, 3],
                           at: RedmineChat::Notifier::FOCUSED_PUSH_DELAY.from_now)
    end
    RedmineChat::Presence.reset
    clear_enqueued_jobs
    chat.membership_for(dlopper).update!(muted: true)
    say(chat, jsmith, 'hi again')
    assert_enqueued_jobs 0, only: ChatPushJob
  end

  def test_focus_runs_out_when_a_tab_goes_quiet
    RedmineChat::Presence.focus(3, 'phone')
    assert RedmineChat::Presence.focused?(3)
    assert_not RedmineChat::Presence.focused?(3, RedmineChat::Presence::FOCUS_TTL.from_now + 1)
    RedmineChat::Presence.focus(3, 'phone')
    RedmineChat::Presence.focus(3, 'desk')
    RedmineChat::Presence.blur(3, 'phone')
    assert RedmineChat::Presence.focused?(3)
    RedmineChat::Presence.blur(3, 'desk')
    assert_not RedmineChat::Presence.focused?(3)
  end

  def test_push_goes_to_each_device_and_forgets_gone_ones
    skip 'redmine_pwa not installed' unless RedmineChat.push?
    chat = direct_chat
    message = say(chat, jsmith, 'is the truck done?')
    ok = subscribe(dlopper, 'a')
    gone = subscribe(dlopper, 'b')
    payloads = []
    WebPush.stubs(:payload_send).with do |args|
      payloads << JSON.parse(args[:message])
      raise WebPush::ExpiredSubscription.new(stub(body: '', inspect: 'gone'), 'push.example') if args[:endpoint] == gone.endpoint

      true
    end
    ChatPushJob.perform_now(message.id, dlopper.id)
    assert_equal 2, payloads.size
    assert_equal jsmith.name, payloads.first['title']
    assert_equal 'is the truck done?', payloads.first['body']
    assert_equal 1, payloads.first['unread']
    assert PwaPushSubscription.exists?(ok.id)
    assert_not PwaPushSubscription.exists?(gone.id)
    assert_nil payloads.first['type'], "chat's own payload, shown by chat's service worker script"
  end

  def test_push_skipped_once_read_and_hides_secrets
    skip 'redmine_pwa not installed' unless RedmineChat.push?
    chat = direct_chat
    secret = say(chat, jsmith, 'alarm 9911', secret: true)
    subscribe(dlopper, 'a')
    WebPush.expects(:payload_send).with { |args| !args[:message].include?('9911') }.once
    ChatPushJob.perform_now(secret.id, dlopper.id)
    chat.membership_for(dlopper).mark_read!(secret.id)
    WebPush.expects(:payload_send).never
    ChatPushJob.perform_now(secret.id, dlopper.id)
  end

  def test_unread_messages_are_emailed_once
    chat = direct_chat
    first = say(chat, jsmith, 'one')
    last = say(chat, jsmith, 'two')
    say(chat, jsmith, 'alarm 9911', secret: true)
    membership = chat.membership_for(dlopper)
    ChatUnreadMailJob.perform_now(membership.id, first.id)
    assert_equal 1, ActionMailer::Base.deliveries.size
    mail = ActionMailer::Base.deliveries.last
    text = mail.text_part.body.to_s
    assert_includes text, 'one'
    assert_includes text, 'two'
    assert_not_includes text, '9911'
    assert_not_includes mail.html_part.body.to_s, '9911'
    ChatUnreadMailJob.perform_now(membership.id, last.id)
    assert_equal 1, ActionMailer::Base.deliveries.size, 'already emailed'
  end

  def test_no_email_once_read_or_for_people_with_push_unless_they_ask
    skip 'redmine_pwa not installed' unless RedmineChat.push?
    chat = direct_chat
    message = say(chat, jsmith, 'one')
    membership = chat.membership_for(dlopper)
    subscribe(dlopper, 'a')
    ChatUnreadMailJob.perform_now(membership.id, message.id)
    assert_empty ActionMailer::Base.deliveries

    dlopper.pref.update!(chat_email: 'always')
    ChatUnreadMailJob.perform_now(membership.id, message.id)
    assert_equal 1, ActionMailer::Base.deliveries.size

    other = say(chat, jsmith, 'two')
    membership.reload.mark_read!(other.id)
    ChatUnreadMailJob.perform_now(membership.id, other.id)
    assert_equal 1, ActionMailer::Base.deliveries.size
  end

  def test_never_email
    chat = direct_chat
    message = say(chat, jsmith, 'one')
    dlopper.pref.update!(chat_email: 'never')
    ChatUnreadMailJob.perform_now(chat.membership_for(dlopper).id, message.id)
    assert_empty ActionMailer::Base.deliveries
  end

  private

  def subscribe(user, name)
    push_device(user, name)
  end
end
