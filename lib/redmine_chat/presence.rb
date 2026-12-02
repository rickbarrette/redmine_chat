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
  # Who is looking at Redmine right now: each open tab says when it gains or loses focus. Someone looking at a tab
  # gets a popup there instead of a push notification. Kept in memory, so it is per server process (Redmine runs
  # one), and starts empty after a restart (people get a push until their tabs reconnect).
  module Presence
    @focused = Hash.new(0)
    @connected = Hash.new(0)
    @lock = Mutex.new

    # Online: at least one Redmine tab open (a live connection), whether or not it's in front. Returns true when
    # this made them come online, or go offline, so others can be told.
    def self.connect(user_id)
      @lock.synchronize { (@connected[user_id] += 1) == 1 }
    end

    def self.disconnect(user_id)
      @lock.synchronize do
        @connected[user_id] -= 1
        next false if @connected[user_id].positive?

        @connected.delete(user_id)
        true
      end
    end

    def self.online?(user_id)
      @lock.synchronize { @connected.key?(user_id) }
    end

    def self.online_ids(user_ids)
      @lock.synchronize { user_ids.select { |id| @connected.key?(id) } }
    end

    def self.focus(user_id)
      @lock.synchronize { @focused[user_id] += 1 }
    end

    def self.blur(user_id)
      @lock.synchronize do
        @focused[user_id] -= 1
        @focused.delete(user_id) if @focused[user_id] <= 0
      end
    end

    def self.focused?(user_id)
      @lock.synchronize { @focused.key?(user_id) }
    end

    def self.reset
      @lock.synchronize do
        @focused.clear
        @connected.clear
      end
    end
  end
end
