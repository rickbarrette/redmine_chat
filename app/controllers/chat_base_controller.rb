#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# What every chat request shares: signed in, allowed to chat, and secret messages past their lifetime wiped
class ChatBaseController < ApplicationController
  before_action :require_login
  before_action :require_chat
  before_action :purge_expired_secrets

  private

  def require_chat
    deny_access unless RedmineChat.allowed?(User.current)
  end

  def purge_expired_secrets
    ChatMessage.purge_expired
  end

  def find_conversation(id = params[:id])
    @conversation = ChatConversation.visible_to(User.current).includes(memberships: :user).find_by(id: id)
    render_404 unless @conversation
  end

  # Signed in as someone else by an admin (redmine_impersonate)
  def impersonating?
    session[:true_user_id].present?
  end

  def render_errors(messages, status: :unprocessable_content)
    render json: { errors: Array(messages) }, status: status
  end
end
