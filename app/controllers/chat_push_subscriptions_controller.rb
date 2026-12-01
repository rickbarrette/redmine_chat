#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Phones and browsers that get push notifications
class ChatPushSubscriptionsController < ChatBaseController
  # This device turned notifications on (or is checking in): it now notifies whoever is signed in. Skipped while
  # an admin is signed in as someone else, so their own device keeps notifying them.
  def create
    return head :no_content if impersonating?

    sub = params.require(:subscription)
    subscription = ChatPushSubscription.register(User.current, endpoint: sub[:endpoint].to_s,
                                                               p256dh: sub.dig(:keys, :p256dh).to_s,
                                                               auth: sub.dig(:keys, :auth).to_s,
                                                               user_agent: request.user_agent)
    return render_errors(subscription.errors.full_messages) unless subscription.persisted?

    render json: { id: subscription.id }, status: :created
  end

  # This device turned notifications off
  def destroy
    User.current.chat_push_subscriptions.where(endpoint_digest: ChatPushSubscription.digest(params[:endpoint])).delete_all
    head :no_content
  end

  # From My account's list
  def remove
    User.current.chat_push_subscriptions.where(id: params[:id]).delete_all
    respond_to do |format|
      format.html { redirect_to my_account_path }
      format.json { head :no_content }
    end
  end
end
