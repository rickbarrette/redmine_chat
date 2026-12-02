#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

require File.expand_path('../test_helper', __dir__)

class ChatSendToIssueTest < Redmine::IntegrationTest
  include ChatTestHelper
  fixtures(*CHAT_FIXTURES)

  setup { setup_chat }
  teardown { teardown_chat }

  def photo_upload(user)
    file = Tempfile.new(['damage', '.txt'])
    file.write('pretend photo')
    file.rewind
    attachment = Attachment.create!(file: Rack::Test::UploadedFile.new(file.path, 'text/plain'), author: user)
    attachment.token
  end

  def test_message_and_its_photo_become_a_note_on_the_issue
    chat = direct_chat
    message = chat.messages.new(user: jsmith, kind: 'text')
    message.body = 'Front bumper is cracked'
    message.attach_tokens([photo_upload(jsmith)], jsmith)
    message.save!

    log_user('jsmith', 'jsmith')
    assert_difference -> { Journal.count } => 1, -> { Attachment.where(container_type: 'Issue', container_id: 1).count } => 1 do
      post "/chat/messages/#{message.id}/issue", params: { issue_id: 1 }, as: :json
    end
    assert_response :success
    assert_equal 1, response.parsed_body['issue_id']
    journal = Issue.find(1).journals.last
    assert_equal jsmith, journal.user
    assert_match(/\AFrom chat, John Smith at .+:\n\nFront bumper is cracked\z/, journal.notes)
    assert journal.details.any? { |d| d.property == 'attachment' }, 'the file shows in the issue history'

    message.delete_for_everyone!
    copy = Issue.find(1).attachments.last
    assert File.exist?(copy.diskfile), 'deleting the chat message keeps the issue its copy'
  end

  def test_needs_permission_and_a_visible_issue
    message = say(direct_chat, jsmith, 'note')
    Role.find(1).remove_permission!(:add_issue_notes)
    log_user('jsmith', 'jsmith')
    post "/chat/messages/#{message.id}/issue", params: { issue_id: 1 }, as: :json
    assert_response :forbidden
    post "/chat/messages/#{message.id}/issue", params: { issue_id: 999 }, as: :json
    assert_response :not_found
  end

  def test_secret_messages_are_never_sent
    message = say(direct_chat, jsmith, 'gate 9911', secret: true)
    log_user('jsmith', 'jsmith')
    post "/chat/messages/#{message.id}/issue", params: { issue_id: 1 }, as: :json
    assert_response :unprocessable_content
    assert_not Journal.where(journalized_id: 1).where('notes LIKE ?', '%9911%').exists?
  end

  def test_find_issues_by_number_or_subject
    log_user('jsmith', 'jsmith')
    get '/chat/issues', params: { q: '#1' }
    assert_equal [1], response.parsed_body['issues'].pluck('id')
    assert response.parsed_body['issues'].first['notes']
    get '/chat/issues', params: { q: 'recipe' }
    assert_includes response.parsed_body['issues'].pluck('id'), 1
  end
end
