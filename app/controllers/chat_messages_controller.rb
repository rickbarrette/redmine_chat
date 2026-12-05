#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A conversation's messages: read (in pages of 50), send, reveal a secret, delete your own
class ChatMessagesController < ChatBaseController
  PAGE = 50

  before_action :find_conversation_for_messages, only: [:index, :create]
  before_action :find_message, only: [:reveal, :update, :destroy, :react, :send_to_issue]

  def index
    scope = @conversation.messages.includes(:user, :attachments, :reminder, reveals: :user, reactions: :user, reply_to: [:user, :attachments])
    scope = scope.where('chat_messages.id < ?', params[:before].to_i) if params[:before].present?
    scope = scope.where('chat_messages.id > ?', params[:after].to_i) if params[:after].present?
    messages = scope.order(id: :desc).limit(PAGE + 1).to_a
    more = messages.size > PAGE
    render json: { messages: messages.first(PAGE).reverse.map { |m| m.as_json_for(User.current) }, more: more }
  end

  # In the Reminders chat the bot answers (plain text only: no files, secrets or replies)
  def create
    bot = @conversation.reminders?
    message = @conversation.messages.new(user: User.current, kind: 'text',
                                         secret: !bot && (ActiveModel::Type::Boolean.new.cast(params[:secret]) || false))
    message.body = params[:body].to_s.strip
    message.attach_tokens(params[:tokens], User.current) unless bot
    message.reply_to = @conversation.messages.find_by(id: params[:reply_to_id]) if params[:reply_to_id].present? && !bot
    return render_errors(message.errors.full_messages) unless message.save

    RedmineChat::Reminders::Bot.reply(message) if bot
    @conversation.membership_for(User.current).mark_read!(bot ? @conversation.messages.maximum(:id) : message.id)
    render json: message.as_json_for(User.current), status: :created
  end

  # Shows a secret message to one person, and keeps a record that they saw it
  def reveal
    return render_errors(l(:error_chat_not_secret)) unless @message.secret?
    return render_errors(l(:error_chat_secret_expired), status: :gone) if @message.expired? || @message.body_ciphertext.nil?
    return render_errors(l(:error_chat_impersonating), status: :forbidden) if impersonating?

    @message.reveal!(User.current)
    @message.reveals.reset
    RedmineChat::Notifier.message_changed(@message)
    render json: @message.as_json_for(User.current, reveal: true)
  end

  # The sender changes their message's words (for a while after sending): no new notifications
  def update
    return render_errors(l(:error_chat_edit_window), status: :forbidden) unless @message.editable_by?(User.current)
    return render_errors(@message.errors.full_messages) unless @message.edit!(params[:body])

    RedmineChat::Notifier.message_changed(@message)
    render json: @message.as_json_for(User.current)
  end

  # Toggles one of the quick reactions on a message
  def react
    return render_errors(l(:error_chat_reaction)) unless ChatReaction::EMOJI.include?(params[:emoji]) && !@message.deleted?

    @message.toggle_reaction!(User.current, params[:emoji])
    RedmineChat::Notifier.message_changed(@message)
    render json: @message.as_json_for(User.current)
  end

  # Copies a message to an issue: its text as a note (saying who wrote it and when) and its files as attachments
  def send_to_issue
    return render_errors(l(:error_chat_send_secret)) if @message.secret? || @message.deleted? || @message.kind != 'text'

    issue = Issue.visible.find_by(id: params[:issue_id])
    return render_404 unless issue
    return deny_access unless User.current.allowed_to?(:add_issue_notes, issue.project)

    note = l(:text_chat_sent_to_issue, name: @message.user&.name.to_s, time: format_time(@message.created_at))
    note = "#{note}\n\n#{@message.body}" if @message.body.present?
    issue.init_journal(User.current, note)
    @message.attachments.each { |a| issue.attachments << a.copy(author: User.current, container: issue) }
    return render_errors(issue.errors.full_messages) unless issue.save

    render json: { issue_id: issue.id, subject: issue.subject, url: issue_path(issue, anchor: "note-#{issue.journals.count}") }
  end

  def destroy
    return deny_access unless @message.user_id == User.current.id && @message.kind == 'text'

    @message.delete_for_everyone! unless @message.deleted?
    head :no_content
  end

  private

  def find_conversation_for_messages
    find_conversation(params[:conversation_id])
  end

  def find_message
    @message = ChatMessage.where(conversation_id: ChatConversation.visible_to(User.current).select(:id))
                          .find_by(id: params[:id])
    render_404 unless @message
  end
end
