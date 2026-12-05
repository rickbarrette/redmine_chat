#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Reminders set from an issue page or a chat message's menu, and the Reminders bot's buttons
class ChatRemindersController < ChatBaseController
  before_action :find_reminder, only: :act

  # This person's open reminders (for them, or that they set), for an issue if issue_id is given
  def index
    scope = ChatReminder.open.where('user_id = :id OR created_by_id = :id', id: User.current.id)
                        .includes(:user, :created_by).order(:due_at).limit(50)
    scope = scope.where(issue_id: params[:issue_id].to_i) if params[:issue_id].present?
    render json: { reminders: scope.map { |r| r.as_json_for(User.current) } }
  end

  # when: "in 1 hour", "tomorrow", "friday 2pm"; about an issue (issue_id) or a chat message (chat_message_id),
  # with an optional note
  def create
    issue = Issue.visible.find_by(id: params[:issue_id]) if params[:issue_id].present?
    return render_404 if params[:issue_id].present? && issue.nil?

    about = find_chat_message if params[:chat_message_id].present?
    return render_404 if params[:chat_message_id].present? && about.nil?

    result = RedmineChat::Reminders.parse(params[:when].to_s, User.current, require_text: false)
    text = [reminder_text(issue, about), params[:note].to_s.squish.presence, result.text.presence].compact.join(' — ')
    return render_errors(l(:error_chat_reminder_no_text)) if text.blank?

    reminder = RedmineChat::Reminders::Bot.create(User.current, [User.current], text, at: result.at,
                                                  recurrence: result.recurrence, time_of_day: result.time_of_day,
                                                  issue: issue, chat_message: about).first
    render json: { reminder: reminder.as_json_for(User.current) }, status: :created
  rescue RedmineChat::Reminders::Parser::Error => e
    render_errors(l("error_chat_reminder_#{e.key}"))
  rescue RedmineChat::Reminders::Bot::Refused => e
    render_errors(e.message)
  end

  # A bot button: cancel, done, stop, or snooze (with snooze: 10m, 1h, 3h or tomorrow)
  def act
    message = ChatMessage.where(reminder_id: @reminder.id, conversation_id: ChatConversation.visible_to(User.current).select(:id))
                         .find_by(id: params[:message_id]) if params[:message_id].present?
    RedmineChat::Reminders::Actions.perform(@reminder, params[:do].to_s, User.current, message: message,
                                                                                      snooze: params[:snooze].to_s)
    render json: { reminder: @reminder.reload.as_json_for(User.current) }
  rescue RedmineChat::Reminders::Actions::Refused => e
    render_errors(e.message)
  end

  private

  def find_reminder
    @reminder = ChatReminder.find_by(id: params[:id])
    render_404 unless @reminder&.manageable_by?(User.current)
  end

  def find_chat_message
    ChatMessage.live.where(conversation_id: ChatConversation.visible_to(User.current).select(:id))
               .where(kind: 'text').find_by(id: params[:chat_message_id])
  end

  # "#123 Subject" for an issue (chat shows it as a link); who said what for a chat message (never a secret's text)
  def reminder_text(issue, about)
    return "##{issue.id} #{issue.subject}" if issue
    return unless about

    if about.secret?
      l(:text_chat_reminder_about_secret, name: about.user&.name.to_s)
    else
      l(:text_chat_reminder_about_message, name: about.user&.name.to_s, text: about.preview.truncate(200))
    end
  end
end
