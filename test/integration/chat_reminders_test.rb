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

class ChatRemindersTest < Redmine::IntegrationTest
  include ChatTestHelper
  include ActiveJob::TestHelper
  fixtures(*CHAT_FIXTURES)

  setup do
    setup_chat
    ActionMailer::Base.deliveries.clear
  end
  teardown do
    teardown_chat
    travel_back
  end

  def tell_bot(text)
    chat = ChatConversation.reminders_for(User.find_by(login: @login))
    post "/chat/conversations/#{chat.id}/messages", params: { body: text }, as: :json
    assert_response :created
    chat.messages.order(:id).last
  end

  def login(name)
    reset! if @login
    @login = name
    log_user(name, %w[jsmith admin].include?(name) ? name : 'foo')
  end

  def bot_message(user, type)
    ChatConversation.reminders_for(user).messages.where(user_id: nil).order(:id).select { |m| m.bot_type == type }.last
  end

  def test_everyone_gets_a_reminders_chat_with_a_hello
    login('jsmith')
    get '/chat/conversations', as: :json
    chat = response.parsed_body['conversations'].find { |c| c['kind'] == 'reminders' }
    assert_equal 'Reminders', chat['title']
    assert_equal 0, chat['unread']
    assert_equal 'help', bot_message(jsmith, 'help').bot_type
    get '/chat/conversations', as: :json
    assert_equal 1, ChatConversation.where(kind: 'reminders').count
  end

  def test_the_bot_sets_a_reminder_and_says_when
    login('jsmith')
    freeze_time do
      reply = tell_bot('remind me in 1 hour to call the parts guy')
      reminder = ChatReminder.last
      assert_equal [jsmith, jsmith], [reminder.user, reminder.created_by]
      assert_equal 'call the parts guy', reminder.text
      assert_equal 1.hour.from_now, reminder.due_at
      assert_equal 'bot', reply.kind
      assert_equal 'set', reply.bot_type
      assert_includes reply.body, '**call the parts guy**'
      assert_not_includes reminder.text_ciphertext, 'parts guy'
      json = reply.as_json_for(jsmith)
      assert_equal reminder.id, json[:bot][:reminder][:id]
      assert json[:bot][:reminder][:manageable]
    end
    assert_enqueued_jobs 0, only: ChatPushJob
  end

  def test_the_bot_explains_what_it_did_not_understand_and_lists
    login('jsmith')
    reply = tell_bot('call the parts guy')
    assert_equal 'error', reply.bot_type
    assert_includes reply.body, "couldn't tell when"
    tell_bot('remind @nobody tomorrow at 9 x')
    assert_includes bot_message(jsmith, 'error').body, '@nobody'
    tell_bot('tomorrow at 9 sweep')
    list = tell_bot('list')
    assert_equal 'list', list.bot_type
    assert_equal ['sweep'], list.as_json_for(jsmith)[:bot][:reminders].pluck(:text)
  end

  def test_a_reminder_for_someone_else_tells_them_and_goes_off_in_their_chat
    login('jsmith')
    tell_bot('remind @dlopper in 2 hours order tires')
    reminder = ChatReminder.last
    assert_equal dlopper, reminder.user
    told = bot_message(dlopper, 'set')
    assert_equal 'reminder', told.kind
    assert_includes told.body, 'John Smith set a reminder for you'
    assert_equal 1, ChatMembership.unread_total(dlopper)
    assert_enqueued_with(job: ChatPushJob, args: [told.id, dlopper.id])

    travel 2.hours + 1.minute
    assert_equal 1, RedmineChat::Reminders::Dispatcher.run
    due = bot_message(dlopper, 'due')
    assert_includes due.body, 'order tires'
    assert_includes due.body, 'From John Smith'
    assert_not due.urgent?
    assert_equal 'sent', reminder.reload.status
    assert_equal 0, RedmineChat::Reminders::Dispatcher.run

    # dlopper finishes it: John hears about it
    RedmineChat::Reminders::Actions.perform(reminder, 'done', dlopper, message: due)
    assert_equal 'done', reminder.reload.status
    assert_equal 'done', due.reload.bot_data['state']
    assert_includes bot_message(jsmith, 'finished').body, 'Dave Lopper finished'
  end

  def test_my_own_reminder_goes_off_even_in_quiet_hours
    reminder = RedmineChat::Reminders::Bot.create(jsmith, [jsmith], 'open up', at: 1.minute.from_now).first
    travel 2.minutes
    RedmineChat::Reminders::Dispatcher.run
    due = bot_message(jsmith, 'due')
    assert due.urgent?
    assert_equal reminder, due.reminder
    ChatPushSubscription.register(jsmith, endpoint: 'https://push.example/a', p256dh: 'k', auth: 'a')
    jsmith.pref.update!(chat_quiet_from: '00:00', chat_quiet_to: '23:59')
    WebPush.expects(:payload_send).once
    ChatPushJob.perform_now(due.id, jsmith.id)
  end

  def test_repeating_reminders_move_to_their_next_time_and_snooze_as_a_copy
    zone = RedmineChat::Reminders.zone_for(jsmith)
    first = zone.now.tomorrow.change(hour: 7, min: 30)
    reminder = RedmineChat::Reminders::Bot.create(jsmith, [jsmith], 'open the shop', at: first, recurrence: 'daily',
                                                                                     time_of_day: '07:30').first
    travel_to first + 1.minute
    RedmineChat::Reminders::Dispatcher.run
    assert_equal 'pending', reminder.reload.status
    assert_equal first + 1.day, reminder.due_at
    due = bot_message(jsmith, 'due')
    assert_difference -> { ChatReminder.count } => 1 do
      RedmineChat::Reminders::Actions.perform(reminder, 'snooze', jsmith, message: due, snooze: '10m')
    end
    copy = ChatReminder.last
    assert_nil copy.recurrence
    assert_equal Time.current + 10.minutes, copy.due_at
    assert_equal 'snoozed', due.reload.bot_data['state']
    assert_equal first + 1.day, reminder.reload.due_at

    RedmineChat::Reminders::Actions.perform(reminder, 'stop', jsmith, message: due)
    assert_equal 'cancelled', reminder.reload.status
  end

  def test_buttons_snooze_and_cancel_and_only_for_the_people_it_concerns
    reminder = RedmineChat::Reminders::Bot.create(jsmith, [jsmith], 'call back', at: 1.minute.from_now).first
    travel 2.minutes
    RedmineChat::Reminders::Dispatcher.run
    due = bot_message(jsmith, 'due')
    login('jsmith')
    post "/chat/reminders/#{reminder.id}/act", params: { do: 'snooze', snooze: '1h', message_id: due.id }, as: :json
    assert_response :success
    assert_equal 'pending', reminder.reload.status
    assert_in_delta 1.hour.from_now, reminder.due_at, 2
    assert_equal 'snoozed', due.reload.bot_data['state']
    post "/chat/reminders/#{reminder.id}/act", params: { do: 'cancel' }, as: :json
    assert_equal 'cancelled', reminder.reload.status

    login('dlopper')
    post "/chat/reminders/#{reminder.id}/act", params: { do: 'cancel' }, as: :json
    assert_response :not_found
  end

  def test_the_notification_has_snooze_and_done_that_work_without_a_session
    reminder = RedmineChat::Reminders::Bot.create(jsmith, [jsmith], 'move the truck', at: 1.minute.from_now).first
    travel 2.minutes
    RedmineChat::Reminders::Dispatcher.run
    due = bot_message(jsmith, 'due')
    payload = RedmineChat::Notifier.push_payload(due, jsmith)
    assert_equal %w[snooze done], payload[:actions].pluck(:action)
    assert_equal "redmine-chat-#{due.conversation_id}-#{due.id}", payload[:tag]
    assert_equal 'move the truck', payload[:body].delete('*')

    post '/chat/reminders/notification', params: { token: 'forged', do: 'done' }, as: :json
    assert_response :not_found
    post '/chat/reminders/notification', params: { token: payload[:token], do: 'done' }, as: :json
    assert_response :no_content
    assert_equal 'done', reminder.reload.status
  end

  def test_remind_me_about_an_issue_or_a_chat_message
    login('jsmith')
    post '/chat/reminders', params: { when: 'tomorrow', issue_id: 1, note: 'ask about the part' }, as: :json
    assert_response :created
    reminder = ChatReminder.last
    assert_equal "##{Issue.find(1).id} #{Issue.find(1).subject} — ask about the part", reminder.text
    assert_equal Issue.find(1), reminder.issue
    get '/chat/reminders', params: { issue_id: 1 }, as: :json
    assert_equal [reminder.id], response.parsed_body['reminders'].pluck('id')

    chat = direct_chat
    message = say(chat, dlopper, 'Can you check the brakes on the F-150?')
    secret = say(chat, dlopper, 'gate code 4411', secret: true)
    post '/chat/reminders', params: { when: 'in 1 hour', chat_message_id: message.id }, as: :json
    assert_response :created
    assert_equal 'Message from Dave Lopper: Can you check the brakes on the F-150?', ChatReminder.last.text
    assert_equal({ conversation_id: chat.id, message_id: message.id }, bot_message(jsmith, 'set').as_json_for(jsmith)[:bot][:about])
    post '/chat/reminders', params: { when: 'in 1 hour', chat_message_id: secret.id }, as: :json
    assert_not_includes ChatReminder.last.text, '4411'

    post '/chat/reminders', params: { when: 'whenever', issue_id: 1 }, as: :json
    assert_response :unprocessable_content
    login('admin')
    post '/chat/reminders', params: { when: 'in 1 hour', chat_message_id: message.id }, as: :json
    assert_response :not_found
  end

  def test_reminders_chat_takes_no_files_or_secrets
    login('jsmith')
    chat = ChatConversation.reminders_for(jsmith)
    post "/chat/conversations/#{chat.id}/messages", params: { body: 'in 1 hour stretch', secret: true }, as: :json
    assert_response :created
    assert_not chat.messages.where(kind: 'text').last.secret?
    patch "/chat/conversations/#{chat.id}", params: { name: 'Mine' }, as: :json
    assert_response :unprocessable_content
  end
end
