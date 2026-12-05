#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A person's conversations: list, start, rename, add people, leave, read and mute
class ChatConversationsController < ChatBaseController
  before_action :find_conversation, except: [:index, :create]
  before_action :require_group, only: [:update, :add_members, :leave]

  def index
    ChatConversation.reminders_for(User.current)
    conversations = ChatConversation.visible_to(User.current).includes(memberships: :user)
                                    .order(Arel.sql('COALESCE(last_message_at, chat_conversations.created_at) DESC'))
                                    .limit(200).to_a
    ids = conversations.map(&:id)
    unread = ChatMembership.unread_counts(User.current, ids)
    last_ids = ChatMessage.where(conversation_id: ids).group(:conversation_id).maximum(:id)
    last = ChatMessage.where(id: last_ids.values).includes(:user, :attachments).index_by(&:conversation_id)
    render json: {
      conversations: conversations.map do |c|
        c.as_json_for(User.current, unread: unread[c.id].to_i, last_message: last[c.id])
      end,
      unread_total: ChatMembership.unread_total(User.current),
      latest_message_id: last_ids.values.max.to_i,
      online: RedmineChat::Presence.online_ids(conversations.flat_map { |c| c.memberships.map(&:user_id) }.uniq - [User.current.id])
    }
  end

  def show
    render json: conversation_json
  end

  # One other person and no name: their direct conversation. Otherwise a group chat.
  def create
    users = RedmineChat.users.where(id: Array(params[:user_ids]).map(&:to_i)).where.not(id: User.current.id).to_a
    return render_errors(l(:error_chat_pick_someone)) if users.empty?

    @conversation = if users.size == 1 && params[:name].blank?
                      ChatConversation.direct_between(User.current, users.first)
                    else
                      ChatConversation.create_group(User.current, users, name: params[:name])
                    end
    @conversation = ChatConversation.includes(memberships: :user).find(@conversation.id)
    RedmineChat::Notifier.members_changed(@conversation)
    render json: conversation_json, status: :created
  end

  def update
    return render_errors(@conversation.errors.full_messages) unless @conversation.rename(params[:name], by: User.current)

    render json: conversation_json
  end

  def add_members
    users = RedmineChat.users.where(id: Array(params[:user_ids]).map(&:to_i)).to_a
    users.select! { |u| @conversation.issue.visible?(u) } if @conversation.issue
    @conversation.add_members(users, by: User.current)
    render json: conversation_json
  end

  def leave
    @conversation.leave(User.current)
    head :no_content
  end

  def read
    membership = @conversation.membership_for(User.current)
    message_id = params[:message_id].presence || @conversation.messages.maximum(:id)
    RedmineChat::Notifier.read(membership) if membership.mark_read!(message_id)
    render json: { unread_total: ChatMembership.unread_total(User.current) }
  end

  def mute
    membership = @conversation.membership_for(User.current)
    membership.update!(muted: ActiveModel::Type::Boolean.new.cast(params[:muted]))
    render json: conversation_json
  end

  private

  def require_group
    render_errors(l(:error_chat_direct_only)) unless @conversation.group?
  end

  def conversation_json
    @conversation.as_json_for(User.current, unread: ChatMembership.unread_counts(User.current, [@conversation.id])[@conversation.id].to_i)
  end
end
