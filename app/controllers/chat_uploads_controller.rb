#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# One file for a message, uploaded on its own (so progress shows and no request gets too big). The message then
# takes the files by their tokens. Files never sent are cleared by Redmine with its other unused uploads.
class ChatUploadsController < ChatBaseController
  def create
    file = params[:file]
    return render_errors(l(:error_chat_no_file)) unless file.respond_to?(:original_filename)

    attachment = Attachment.new(file: file, author: User.current)
    if attachment.save
      render json: { token: attachment.token, filename: attachment.filename }, status: :created
    else
      render_errors(attachment.errors.full_messages.map { |m| "#{file.original_filename}: #{m}" })
    end
  end
end
