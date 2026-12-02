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

class ChatMentionsTest < ActiveSupport::TestCase
  include ChatTestHelper
  include ActiveJob::TestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def crew
    ChatConversation.create_group(jsmith, [dlopper, rhill], name: 'Crew')
  end

  def logins(*users)
    users.index_by { |u| u.login.downcase }
  end

  def found(text, *users)
    RedmineChat::Mentions.users(text, logins(*users)).map(&:login)
  end

  def test_finds_member_logins
    assert_equal %w[dlopper], found('hey @dlopper, look', dlopper, rhill)
    assert_equal %w[dlopper rhill], found('@dlopper and @RHILL', dlopper, rhill)
    assert_equal [], found('email dlopper@example.com', dlopper)
    assert_equal [], found('@dlopperx is someone else', dlopper)
    assert_equal [], found('@nobody', dlopper)
    assert_equal %w[dlopper], found('done @dlopper.', dlopper)
  end

  def test_logins_that_are_email_addresses
    user = User.new(login: 'ann@example.com')
    user.id = 99
    assert_equal ['ann@example.com'], RedmineChat::Mentions.users('ask @ann@example.com.', 'ann@example.com' => user).map(&:login)
  end

  def test_highlights_mentions_with_names_but_not_in_code
    message = say(crew, jsmith, "@dlopper the truck\n\n`@rhill`")
    assert_includes message.html, %(<span class="chat-mention" data-user-id="3">@Dave Lopper</span>)
    assert_includes message.html, '<code>@rhill</code>'
    assert_equal [3], message.mentions.map(&:id)
    assert_equal 'Dave Lopper the truck @rhill', message.preview.sub('@Dave Lopper', 'Dave Lopper')
    assert_equal [3], message.as_json_for(dlopper)[:mentions]
  end

  def test_only_members_count
    message = say(direct_chat, jsmith, '@rhill can you look?')
    assert_empty message.mentions
    assert_not_includes message.html, 'chat-mention'
  end

  def test_a_mention_alerts_someone_who_muted_the_chat
    chat = crew
    chat.membership_for(dlopper).update!(muted: true)
    chat.membership_for(rhill).update!(muted: true)
    message = say(chat, jsmith, '@dlopper the truck is ready')
    assert_enqueued_with(job: ChatPushJob, args: [message.id, 3])
    assert_enqueued_jobs 1, only: ChatPushJob
    membership = chat.membership_for(dlopper).reload
    assert_equal message.id, membership.last_mention_message_id
    assert membership.mention_pending?
    assert_equal 1, ChatMembership.unread_total(dlopper), 'counts while the mention is unread'
    assert_equal 0, ChatMembership.unread_total(rhill)
    assert chat.as_json_for(dlopper)[:mentioned]

    payload = RedmineChat::Notifier.push_payload(message, dlopper)
    assert_match(/John Smith mentioned you: /, payload[:body])

    membership.mark_read!(message.id)
    assert_not membership.reload.mention_pending?
    assert_equal 0, ChatMembership.unread_total(dlopper)
  end

  def test_secret_messages_and_the_sender_are_not_alerted
    chat = crew
    chat.membership_for(dlopper).update!(muted: true)
    secret = say(chat, jsmith, '@dlopper code 9911', secret: true)
    assert_not(enqueued_jobs.any? { |j| j['job_class'] == 'ChatPushJob' && j['arguments'] == [secret.id, 3] })
    assert_equal 0, chat.membership_for(dlopper).reload.last_mention_message_id

    own = say(chat, jsmith, 'note to self @jsmith')
    assert_empty own.alerted_user_ids
  end

  def test_members_carry_their_login_for_the_picker
    member = crew.as_json_for(jsmith)[:members].find { |m| m[:id] == 3 }
    assert_equal 'dlopper', member[:login]
  end
end
