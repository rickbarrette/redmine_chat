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

class ChatConversationTest < ActiveSupport::TestCase
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_two_people_have_one_direct_chat
    first = ChatConversation.direct_between(jsmith, dlopper)
    assert_equal first, ChatConversation.direct_between(dlopper, jsmith)
    assert_equal [2, 3], first.memberships.map(&:user_id).sort
    assert first.direct?
  end

  def test_only_members_see_a_chat
    chat = direct_chat
    assert_includes ChatConversation.visible_to(jsmith), chat
    assert_not_includes ChatConversation.visible_to(User.find(1)), chat
  end

  def test_titles
    chat = direct_chat
    assert_equal dlopper.name, chat.title_for(jsmith)
    group = ChatConversation.create_group(jsmith, [dlopper, User.find(1)])
    assert_equal [User.find(1).name, dlopper.name].sort.join(', '), group.title_for(jsmith)
    group.update!(name: 'Shop floor')
    assert_equal 'Shop floor', group.title_for(jsmith)
  end

  def test_added_people_see_history_without_it_counting_as_unread
    group = ChatConversation.create_group(jsmith, [dlopper], name: 'Crew')
    say(group, jsmith, 'hello')
    group.add_members([User.find(1)], by: jsmith)
    admin = group.reload.membership_for(User.find(1))
    assert_equal group.messages.where(kind: 'text').maximum(:id), admin.last_read_message_id
    assert_equal 'system', group.messages.order(:id).last.kind
    assert_equal 0, ChatMembership.unread_total(User.find(1))
  end

  def test_direct_chats_cant_change_members
    chat = direct_chat
    assert_equal [], chat.add_members([User.find(1)], by: jsmith)
    chat.leave(jsmith)
    assert chat.reload.member?(jsmith)
  end

  def test_last_one_out_removes_the_chat
    group = ChatConversation.create_group(jsmith, [dlopper])
    group.leave(dlopper)
    assert ChatConversation.exists?(group.id)
    group.reload.leave(jsmith)
    assert_not ChatConversation.exists?(group.id)
  end

  def test_issue_chat_starts_with_the_assignee_then_others_join
    issue = Issue.find(1)
    issue.update_column(:assigned_to_id, 3)
    chat = ChatConversation.for_issue(issue, jsmith)
    assert_equal issue.id, chat.issue_id
    assert_equal [2, 3], chat.memberships.map(&:user_id).sort
    assert_equal chat, ChatConversation.for_issue(issue, User.find(1))
    assert chat.reload.member?(User.find(1))
  end

  def test_unread_counts
    chat = direct_chat
    first = say(chat, jsmith, 'one')
    say(chat, jsmith, 'two')
    assert_equal({ chat.id => 2 }, ChatMembership.unread_counts(dlopper))
    assert_equal 0, ChatMembership.unread_total(jsmith)
    membership = chat.membership_for(dlopper)
    assert membership.mark_read!(first.id)
    assert_not membership.mark_read!(first.id - 1), 'never moves back'
    assert_equal 1, ChatMembership.unread_total(dlopper)
    membership.update!(muted: true)
    assert_equal 0, ChatMembership.unread_total(dlopper)
  end

  def test_deleting_a_user_keeps_their_messages_as_anonymous
    user = User.generate!
    chat = ChatConversation.direct_between(jsmith, user)
    message = say(chat, user, 'bye')
    user.destroy
    assert_equal User.anonymous.id, message.reload.user_id
    assert_not ChatMembership.exists?(user_id: user.id)
  end
end
