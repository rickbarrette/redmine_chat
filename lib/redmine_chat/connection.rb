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
  # A browser's live connection. Signs in exactly like a Redmine page: the session's user and session token, which
  # stops working when they sign out or the session expires.
  class Connection < ActionCable::Connection::Base
    identified_by :current_user, :session_token

    def connect
      reject_unauthorized_connection unless same_site?
      self.session_token = request.session[:tk]
      self.current_user = find_user || reject_unauthorized_connection
    end

    # Still signed in? Checked now and then by the channel, since a connection can stay open for days
    def session_valid?
      return true if Rails.application.config.redmine_verify_sessions == false

      User.verify_session_token(current_user.id, session_token) && current_user.reload.active?
    rescue ActiveRecord::RecordNotFound
      false
    end

    private

    def find_user
      user_id = request.session[:user_id]
      return if user_id.blank?
      if Rails.application.config.redmine_verify_sessions != false
        return unless User.verify_session_token(user_id, session_token)
      end

      user = User.active.find_by(id: user_id)
      user if RedmineChat.allowed?(user)
    end

    # Browsers always send the page's origin with a WebSocket, and another site's page must not connect with the
    # signed-in person's cookies
    def same_site?
      origin = request.headers['Origin']
      origin.present? && URI.parse(origin).host == request.host
    rescue URI::InvalidURIError
      false
    end
  end
end
