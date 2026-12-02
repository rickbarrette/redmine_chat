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
  # @mentions in message text: @ and a chat member's login. Logins can hold dots, dashes and @ (some are email
  # addresses), so the longest member login at the start of the word is the one meant, as long as a letter or digit
  # doesn't follow it ("@ann," is Ann; "@annabel" isn't, unless that's a member too).
  module Mentions
    TOKEN = /(?<![\w@.])@([a-z0-9_\-@.]+)/i

    # Yields each mention's start, length (with the @) and user
    def self.each(text, users_by_login)
      return if text.blank? || users_by_login.blank?

      text.to_s.scan(TOKEN) do
        match = Regexp.last_match
        token = match[1]
        login = token.dup
        user = nil
        until login.empty?
          user = users_by_login[login.downcase]
          break if user && !token[login.length].to_s.match?(/\w/)

          user = nil
          login = login[0...-1]
        end
        yield match.begin(0), login.length + 1, user if user
      end
    end

    def self.users(text, users_by_login)
      found = []
      each(text, users_by_login) { |_start, _length, user| found << user }
      found.uniq
    end
  end
end
