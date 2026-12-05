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

# Push moved to redmine_pwa: chat's server key and devices are handed over once, so phones keep notifying
class ChatPushHandoverTest < ActiveSupport::TestCase
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup do
    skip 'redmine_pwa not installed' unless RedmineChat.push?
    setup_chat
    @dir = Dir.mktmpdir
    Attachment.stubs(:storage_path).returns(@dir)
    RedmineChat::PushHandover.reset!
  end

  teardown do
    RedmineChat::PushHandover.reset!
    FileUtils.rm_rf(@dir) if @dir
    teardown_chat if @previous_queue_adapter
  end

  def chat_key(public_key = 'chat-public', private_key = 'chat-private')
    FileUtils.mkdir_p(RedmineChat.storage_dir)
    File.write(RedmineChat::PushHandover.key_file, { public_key: public_key, private_key: private_key }.to_json)
  end

  def old_device(user, name)
    endpoint = "https://push.example/#{name}"
    ChatPushSubscription.create!(user_id: user.id, endpoint: endpoint, endpoint_digest: Digest::SHA256.hexdigest(endpoint),
                                 p256dh: 'k', auth: 'a', user_agent: 'Chrome/1 Android', created_at: 3.days.ago)
  end

  test "chat's key and devices move to redmine_pwa" do
    chat_key
    old_device(jsmith, 'a')
    old_device(dlopper, 'b')
    RedmineChat::PushHandover.run
    assert_equal 'chat-public', RedminePwa::Vapid.public_key
    assert_equal %w[https://push.example/a https://push.example/b], PwaPushSubscription.order(:endpoint).pluck(:endpoint)
    assert_equal [jsmith.id, dlopper.id], PwaPushSubscription.order(:endpoint).pluck(:user_id)
    assert_equal 0, ChatPushSubscription.count
  end

  test "a device already in redmine_pwa stays as it is" do
    chat_key
    old_device(jsmith, 'a')
    push_device(dlopper, 'a')
    RedmineChat::PushHandover.run
    assert_equal [dlopper.id], PwaPushSubscription.pluck(:user_id)
  end

  test "when redmine_pwa has a key of its own, chat's devices are dropped (they subscribe again themselves)" do
    RedminePwa::Vapid.public_key # makes redmine_pwa's own key
    chat_key
    old_device(jsmith, 'a')
    RedmineChat::PushHandover.run
    assert_not_equal 'chat-public', RedminePwa::Vapid.public_key
    assert_equal 0, PwaPushSubscription.count
    assert_equal 0, ChatPushSubscription.count
  end

  test "runs once per process" do
    chat_key
    RedmineChat::PushHandover.run
    old_device(jsmith, 'late')
    RedmineChat::PushHandover.run
    assert_equal 1, ChatPushSubscription.count
  end
end
