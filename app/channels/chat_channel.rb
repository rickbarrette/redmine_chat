#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Each signed-in tab's live feed: new messages, reads, typing and member changes for all of the person's chats.
# The browser also says here when it gains or loses focus (see RedmineChat::Presence), and that someone is typing.
class ChatChannel < ActionCable::Channel::Base
  periodically :check_session, every: 5.minutes

  def subscribed
    RedmineChat::Reminders::Ticker.ensure_running
    stream_for "user:#{current_user.id}"
    RedmineChat::Notifier.presence_changed(current_user, true) if RedmineChat::Presence.connect(current_user.id)
  end

  def unsubscribed
    RedmineChat::Presence.blur(current_user.id, presence_key)
    RedmineChat::Notifier.presence_changed(current_user, false) if RedmineChat::Presence.disconnect(current_user.id)
  end

  # Sent on every change, and every half minute while the tab is in front (see Presence)
  def focus(data)
    if data['focused'] == true
      RedmineChat::Presence.focus(current_user.id, presence_key)
    else
      RedmineChat::Presence.blur(current_user.id, presence_key)
    end
  end

  # Typing... goes to the conversation's other members, and is never stored
  def typing(data)
    conversation = ChatConversation.visible_to(current_user).find_by(id: data['conversation_id'])
    return unless conversation

    payload = { type: 'typing', conversation_id: conversation.id, user_id: current_user.id, name: current_user.name }
    conversation.memberships.each do |membership|
      self.class.broadcast_to("user:#{membership.user_id}", payload) unless membership.user_id == current_user.id
    end
  end

  private

  # This tab, among someone's tabs
  def presence_key
    @presence_key ||= SecureRandom.hex(8)
  end

  # Signed out, or the session expired: close the connection (the page reconnects only if still signed in)
  def check_session
    connection.close(reason: 'unauthorized', reconnect: false) unless connection.session_valid?
  end
end
