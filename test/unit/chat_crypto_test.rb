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

class ChatCryptoTest < ActiveSupport::TestCase
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def test_message_text_is_encrypted_in_the_database
    message = say(direct_chat, jsmith, 'gate code 4321')
    stored = ChatMessage.connection.select_value("SELECT body_ciphertext FROM chat_messages WHERE id = #{message.id}")
    assert_not_includes stored, '4321'
    assert_equal 'gate code 4321', ChatMessage.find(message.id).body
  end

  def test_key_is_kept_in_a_private_file_not_the_database
    RedmineChat::Crypto.encrypt('x')
    assert File.exist?(RedmineChat::Crypto.key_file)
    assert_equal '600', format('%o', File.stat(RedmineChat::Crypto.key_file).mode & 0o777)
    assert_not Setting.where("value LIKE ?", "%#{File.read(RedmineChat::Crypto.key_file).strip}%").exists?
  end

  def test_old_keys_still_read_after_a_change
    old_key = Base64.strict_encode64(SecureRandom.bytes(32))
    new_key = Base64.strict_encode64(SecureRandom.bytes(32))
    ciphertext = with_env(old_key) { RedmineChat::Crypto.encrypt('before') }
    with_env("#{new_key},#{old_key}") do
      assert_equal 'before', RedmineChat::Crypto.decrypt(ciphertext)
    end
    with_env(new_key) do
      assert_equal RedmineChat::Crypto::UNREADABLE, RedmineChat::Crypto.decrypt(ciphertext)
    end
  end

  private

  def with_env(value)
    previous = ENV['REDMINE_CHAT_KEY']
    ENV['REDMINE_CHAT_KEY'] = value
    yield
  ensure
    ENV['REDMINE_CHAT_KEY'] = previous
  end
end
