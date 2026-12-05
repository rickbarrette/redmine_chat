#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Snooze and Done pressed on a reminder's notification. The service worker has no form token and may have no
# session, so the notification carries a token signed for that person and that reminder message (sent encrypted to
# their device inside the push).
class ChatReminderActionsController < ApplicationController
  skip_before_action :check_if_login_required, :check_password_change, :check_twofa_activation, raise: false
  skip_forgery_protection

  def create
    data = RedmineChat::Reminders.verify_action_token(params[:token])
    message = data && ChatMessage.find_by(id: data['m'])
    user = data && User.active.find_by(id: data['u'])
    return head :not_found unless message&.reminder && user && RedmineChat.allowed?(user)

    action = params[:do].to_s == 'snooze' ? 'snooze' : 'done'
    RedmineChat::Reminders::Actions.perform(message.reminder, action, user, message: message, snooze: '1h')
    head :no_content
  rescue RedmineChat::Reminders::Actions::Refused
    head :unprocessable_content
  end
end
