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
  # Chat choices on My account, kept with the person's other preferences
  module UserPreferencePatch
    def self.included(base)
      base.class_eval do
        safe_attributes 'chat_email', 'chat_sound', 'chat_quiet_from', 'chat_quiet_to'
      end
    end

    # Quiet hours (HH:MM, both or neither): see RedmineChat::QuietHours
    def chat_quiet_from
      self[:chat_quiet_from].to_s
    end

    def chat_quiet_from=(value)
      self[:chat_quiet_from] = value.to_s.match?(RedmineChat::QuietHours::FORMAT) ? value.to_s : ''
    end

    def chat_quiet_to
      self[:chat_quiet_to].to_s
    end

    def chat_quiet_to=(value)
      self[:chat_quiet_to] = value.to_s.match?(RedmineChat::QuietHours::FORMAT) ? value.to_s : ''
    end

    # When unread messages are emailed: no_push (only with no phone or browser getting notifications), always, never
    def chat_email
      RedmineChat::EMAIL_MODES.include?(self[:chat_email]) ? self[:chat_email] : 'no_push'
    end

    def chat_email=(value)
      self[:chat_email] = RedmineChat::EMAIL_MODES.include?(value) ? value : 'no_push'
    end

    # The sound for chat: off, beep (with popups), retro (send and receive), or custom (the administrator's uploaded
    # send and receive sounds). Saved as '0', '1' or 'retro', so
    # the earlier on/off choice still reads the same.
    def chat_sound
      case self[:chat_sound]
      when '0' then 'off'
      when 'retro', 'custom' then self[:chat_sound]
      else 'beep'
      end
    end

    def chat_sound=(value)
      self[:chat_sound] =
        case value.to_s
        when 'retro', 'custom' then value.to_s
        when 'off', '0', 'false', '' then '0'
        else '1'
        end
    end
  end
end
