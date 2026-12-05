#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# The push service replaced a device's subscription (Chrome does this now and then). The service worker sends the
# new one here at once, so pushes keep arriving before the app is next opened. A service worker has no form token
# and may have no session, so instead of a login it proves the old subscription: its endpoint and its auth secret,
# which only that browser and this server know.
class ChatPushSubscriptionRenewalsController < ApplicationController
  skip_before_action :check_if_login_required, :check_password_change, :check_twofa_activation, raise: false
  skip_forgery_protection

  def create
    old = params.require(:old_subscription)
    sub = params.require(:subscription)
    subscription = ChatPushSubscription.find_by(endpoint_digest: ChatPushSubscription.digest(old[:endpoint]))
    unless subscription && ActiveSupport::SecurityUtils.secure_compare(subscription.auth, old.dig(:keys, :auth).to_s)
      return head :not_found
    end

    subscription.renew(endpoint: sub[:endpoint].to_s, p256dh: sub.dig(:keys, :p256dh).to_s,
                       auth: sub.dig(:keys, :auth).to_s)
    subscription.errors.any? ? head(:unprocessable_content) : head(:no_content)
  end
end
