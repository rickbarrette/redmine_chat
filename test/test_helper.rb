#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Load the Redmine helper
require File.expand_path('../../../test/test_helper', __dir__)

# Chat for the Developer role (jsmith and dlopper in the fixtures; admin always). rhill has no role, so can't chat.
module ChatTestHelper
  def setup_chat
    # Chat tables aren't fixtures: start empty (rolled back with each test)
    [ChatReaction, ChatSecretReveal, ChatPushSubscription, ChatReminder, ChatMembership, ChatConversation].each(&:delete_all)
    PwaPushSubscription.delete_all if RedmineChat.push?
    Attachment.where(container_type: 'ChatMessage').delete_all
    ChatMessage.delete_all
    Role.find(2).add_permission!(:use_chat)
    Role.non_member.remove_permission!(:use_chat)
    Role.anonymous.remove_permission!(:use_chat)
    @previous_queue_adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :test
    RedmineChat::Presence.reset
    User.current = nil
  end

  def teardown_chat
    ActiveJob::Base.queue_adapter = @previous_queue_adapter if @previous_queue_adapter
    RedmineChat::Presence.reset
  end

  def jsmith = User.find(2)
  def dlopper = User.find(3)
  def rhill = User.find(4)

  def direct_chat
    ChatConversation.direct_between(jsmith, dlopper)
  end

  # A device getting push notifications (through redmine_pwa)
  def push_device(user, name = 'a')
    PwaPushSubscription.register(user, endpoint: "https://push.example/#{name}", p256dh: 'key', auth: 'auth')
  end

  def say(conversation, user, text, **attrs)
    message = conversation.messages.new(user: user, kind: 'text', **attrs)
    message.body = text
    message.save!
    message
  end
end

CHAT_FIXTURES = %i[projects users email_addresses user_preferences members member_roles roles issues trackers
                   projects_trackers issue_statuses enabled_modules enumerations workflows].freeze
