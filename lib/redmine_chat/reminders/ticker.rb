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
  module Reminders
    # A thread in the Redmine process that sends due reminders every EVERY seconds. Started by the first page or
    # live connection after a boot, so no cron is needed (`rake redmine_chat:reminders` does the same from cron, for
    # anyone who'd rather). Reminders are kept in the database, so a restart only delays them until it's back.
    module Ticker
      EVERY = 15
      NAME = 'redmine_chat_reminders'
      LOCK = Mutex.new

      def self.ensure_running
        return if Rails.env.test? || running?

        LOCK.synchronize do
          return if running?

          thread = Thread.new { loop_forever }
          thread.name = NAME
        end
      end

      # Found by name, not kept in a variable: development mode reloads this file, and mustn't start a second one
      def self.running?
        Thread.list.any? { |t| t.name == NAME && t.alive? }
      end

      def self.loop_forever
        loop do
          sleep EVERY
          Rails.application.reloader.wrap { RedmineChat::Reminders::Dispatcher.run }
        rescue StandardError => e
          Rails.logger.error("redmine_chat: reminders: #{e.class} #{e.message}")
        end
      end
    end
  end
end
