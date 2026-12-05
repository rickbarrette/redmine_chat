#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineChat
  # Push notifications moved to redmine_pwa (2026.12). Chat made its own server key (files/redmine_chat/vapid.json)
  # and kept its own devices; this hands both to redmine_pwa once, so phones keep getting notifications without
  # anyone turning them on again. Runs on the first page or push after an upgrade, in each process, until done.
  module PushHandover
    def self.run
      return if @done
      return unless RedmineChat.push?

      conn = ActiveRecord::Base.connection
      return @done = true unless conn.table_exists?(:chat_push_subscriptions)
      return unless conn.table_exists?(:pwa_push_subscriptions) # redmine_pwa not migrated yet: next time

      move_devices if same_key?
      ChatPushSubscription.delete_all
      @done = true
    rescue StandardError => e
      Rails.logger.error("redmine_chat: handing push devices to redmine_pwa failed: #{e.class} #{e.message}")
    end

    def self.key_file
      File.join(RedmineChat.storage_dir, 'vapid.json')
    end

    # Devices only work with the key they subscribed with: give redmine_pwa chat's key, unless it has its own
    # already (then the devices subscribe again by themselves on their next visit, since permission is given)
    def self.same_key?
      return false unless File.exist?(key_file)

      keys = JSON.parse(File.read(key_file))
      RedminePwa::Vapid.adopt(public_key: keys['public_key'], private_key: keys['private_key']) ||
        RedminePwa::Vapid.public_key == keys['public_key']
    end

    def self.move_devices
      ChatPushSubscription.find_each do |old|
        next if PwaPushSubscription.exists?(endpoint_digest: old.endpoint_digest)

        PwaPushSubscription.create!(old.attributes.slice('user_id', 'endpoint', 'endpoint_digest', 'p256dh', 'auth',
                                                         'user_agent', 'last_used_at', 'created_at'))
      rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
        next
      end
    end

    # For tests
    def self.reset!
      @done = false
    end
  end
end
