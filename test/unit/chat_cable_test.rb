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

class ChatConnectionTest < ActionCable::Connection::TestCase
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)
  tests RedmineChat::Connection

  setup { setup_chat }
  teardown { teardown_chat }

  def test_connects_as_the_signed_in_person
    connect '/chat/cable', session: { user_id: 2 }, headers: { 'Origin' => 'http://test.host' }
    assert_equal jsmith, connection.current_user
  end

  def test_rejects_without_a_session_another_site_or_no_permission
    assert_reject_connection { connect '/chat/cable', headers: { 'Origin' => 'http://test.host' } }
    assert_reject_connection { connect '/chat/cable', session: { user_id: 2 }, headers: { 'Origin' => 'https://evil.example' } }
    assert_reject_connection { connect '/chat/cable', session: { user_id: 2 } }
    assert_reject_connection { connect '/chat/cable', session: { user_id: 4 }, headers: { 'Origin' => 'http://test.host' } }
  end

  def test_session_token_is_checked_like_redmine_pages
    Rails.application.config.redmine_verify_sessions = true
    token = jsmith.generate_session_token
    assert_reject_connection do
      connect '/chat/cable', session: { user_id: 2, tk: 'stale' }, headers: { 'Origin' => 'http://test.host' }
    end
    connect '/chat/cable', session: { user_id: 2, tk: token }, headers: { 'Origin' => 'http://test.host' }
    assert connection.session_valid?
    Token.where(value: token).delete_all
    assert_not connection.session_valid?
  ensure
    Rails.application.config.redmine_verify_sessions = false
  end
end

class ChatChannelTest < ActionCable::Channel::TestCase
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_streams_the_persons_feed_and_tracks_focus
    stub_connection current_user: jsmith, session_token: nil
    subscribe
    assert_has_stream ChatChannel.broadcasting_for('user:2')
    perform :focus, focused: true
    assert RedmineChat::Presence.focused?(2)
    perform :focus, focused: false
    assert_not RedmineChat::Presence.focused?(2)
    perform :focus, focused: true
    unsubscribe
    assert_not RedmineChat::Presence.focused?(2)
  end

  def test_coming_online_and_going_offline_tells_people_who_share_a_chat
    direct_chat
    stub_connection current_user: jsmith, session_token: nil
    assert_broadcast_on(ChatChannel.broadcasting_for('user:3'), type: 'presence', user_id: 2, online: true) { subscribe }
    assert RedmineChat::Presence.online?(2)
    assert_no_broadcasts(ChatChannel.broadcasting_for('user:4')) { unsubscribe }
    assert_not RedmineChat::Presence.online?(2)
  end

  def test_a_second_tab_does_not_announce_again
    direct_chat
    RedmineChat::Presence.connect(2)
    stub_connection current_user: jsmith, session_token: nil
    assert_no_broadcasts(ChatChannel.broadcasting_for('user:3')) { subscribe }
    unsubscribe
    assert RedmineChat::Presence.online?(2), 'the other tab is still open'
  end

  def test_typing_goes_to_the_other_members_only
    chat = direct_chat
    stub_connection current_user: jsmith, session_token: nil
    subscribe
    assert_broadcasts(ChatChannel.broadcasting_for('user:3'), 1) do
      assert_no_broadcasts(ChatChannel.broadcasting_for('user:2')) do
        perform :typing, conversation_id: chat.id
      end
    end
    other = ChatConversation.create_group(dlopper, [User.find(1)])
    assert_no_broadcasts(ChatChannel.broadcasting_for('user:3')) { perform :typing, conversation_id: other.id }
  end
end
