#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# The chat page, and the small lookups the chat in every page uses
class ChatController < ChatBaseController
  def index
    @conversation_id = params[:id].to_i if params[:id]
    @html_title = [l(:label_chat)]
  end

  # Messages since the last one seen, for a page whose live connection is down
  # Message text matching q in this person's chats. Text is encrypted, so recent messages are decrypted and
  # matched here: up to SEARCH_SCAN of them, newest first, never secret ones.
  SEARCH_SCAN = 5000
  SEARCH_RESULTS = 30

  def search
    query = params[:q].to_s.strip.downcase
    return render json: { results: [], complete: true } if query.length < 2

    conversations = ChatConversation.visible_to(User.current).includes(memberships: :user).index_by(&:id)
    scope = ChatMessage.where(conversation_id: conversations.keys).live.where(kind: 'text', secret: false)
                       .where.not(body_ciphertext: nil).includes(:user).order(id: :desc)
    results = []
    scanned = 0
    scope.limit(SEARCH_SCAN).each do |message|
      scanned += 1
      text = message.body.to_s
      at = text.downcase.index(query)
      next unless at

      results << search_result(message, conversations[message.conversation_id], text, at, query.length)
      break if results.size >= SEARCH_RESULTS
    end
    render json: { results: results, complete: scanned < SEARCH_SCAN }
  end

  def updates
    after = params[:after].to_i
    messages = ChatMessage.where(conversation_id: ChatConversation.visible_to(User.current).select(:id))
                          .where('id > ?', after).order(:id).limit(200).includes(:user, :attachments)
    render json: { messages: messages.map { |m| m.as_json_for(User.current) },
                   unread_total: ChatMembership.unread_total(User.current) }
  end

  # People to start a chat with or add to one. With permissions (Send to…), can_open says whether each has any
  # of them, so could open the link; it's only a hint, the linked page does its own checking.
  def users
    scope = RedmineChat.users.where.not(id: User.current.id)
    scope = scope.like(params[:q]) if params[:q].present?
    users = scope.sorted.limit(25).to_a
    permissions = params[:permissions].to_s.split(',').first(20).filter_map { |p| Redmine::AccessControl.permission(p.to_sym)&.name }
    render json: {
      users: users.map do |u|
        person = { id: u.id, name: u.name, login: u.login }
        person[:can_open] = permissions.any? { |p| u.allowed_to_globally?(p) } if permissions.any?
        person
      end
    }
  end

  # Subjects for #123 links in messages, only for issues this person can see
  # Issues by id (for #123 links), or found by number or subject (q) for Send to issue. Only ones this person can
  # see; notes says whether they can add a note to it.
  def issues
    issues = if params[:q].present?
               find_issues(params[:q].to_s.strip)
             else
               ids = params[:ids].to_s.split(',').map(&:to_i).select(&:positive?).uniq.first(50)
               Issue.visible.where(id: ids).includes(:tracker, :status, :project)
             end
    render json: {
      issues: issues.map do |issue|
        { id: issue.id, subject: issue.subject, tracker: issue.tracker.name, status: issue.status.name,
          closed: issue.closed?, url: issue_path(issue), project: issue.project.name,
          notes: User.current.allowed_to?(:add_issue_notes, issue.project) }
      end
    }
  end

  # "Discuss" on an issue: its group chat
  def discuss
    issue = Issue.visible.find_by(id: params[:issue_id])
    return render_404 unless issue

    conversation = ChatConversation.for_issue(issue, User.current)
    redirect_to chat_conversation_page_path(conversation)
  end

  private

  # A line of the message around the match, with where the match is in it
  def search_result(message, conversation, text, at, length)
    start = [at - 40, 0].max
    snippet = text[start, 120].to_s.gsub(/\s+/, ' ')
    lead = start.positive? ? '…' : ''
    { id: message.id, conversation_id: message.conversation_id, title: conversation.title_for(User.current),
      user_name: message.user&.name.to_s, created_at: message.created_at&.iso8601,
      snippet: lead + snippet, match_at: lead.length + text[start...at].to_s.gsub(/\s+/, ' ').length, match_length: length }
  end

  def find_issues(query)
    scope = Issue.visible.includes(:tracker, :status, :project)
    number = query.delete_prefix('#')
    if number.match?(/\A\d+\z/)
      scope.where(id: number.to_i).to_a
    else
      scope.where('LOWER(issues.subject) LIKE ?', "%#{ActiveRecord::Base.sanitize_sql_like(query.downcase)}%")
           .references(:status).order(IssueStatus.arel_table[:is_closed].asc, Issue.arel_table[:updated_on].desc)
           .limit(10).to_a
    end
  end
end
