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
  # Who is looking at Redmine right now: each open tab says when it gains or loses focus, and says it again every
  # half minute while it stays in front. Someone looking at a tab gets a popup there, and their phone's push waits a
  # little (see Notifier). A tab's focus runs out after FOCUS_TTL without word from it: a phone that was locked, or a
  # page Android froze, can't always say it went away. Kept in memory, so it is per server process (Redmine runs
  # one), and starts empty after a restart.
  module Presence
    FOCUS_TTL = 75.seconds

    @focused = Hash.new { |h, k| h[k] = {} }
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

    # A tab (key) is in front, or still is
    def self.focus(user_id, key, at = Time.current)
      @lock.synchronize { @focused[user_id][key] = at + FOCUS_TTL }
    end

    def self.blur(user_id, key)
      @lock.synchronize do
        next unless @focused.key?(user_id)

        @focused[user_id].delete(key)
        @focused.delete(user_id) if @focused[user_id].empty?
      end
    end

    def self.focused?(user_id, at = Time.current)
      @lock.synchronize do
        next false unless @focused.key?(user_id)

        tabs = @focused[user_id]
        tabs.delete_if { |_, expires| expires <= at }
        @focused.delete(user_id) if tabs.empty?
        tabs.any?
      end
    end

    def self.reset
      @lock.synchronize do
        @focused.clear
        @connected.clear
      end
    end
  end
end
