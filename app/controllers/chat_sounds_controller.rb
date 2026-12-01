#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
# Custom send and receive sounds: played to anyone who chats, uploaded or removed by administrators in the
# plugin's settings (saved straight away, since the settings form can't carry files)
class ChatSoundsController < ChatBaseController
  before_action :require_admin, only: %i[create destroy]
  skip_before_action :purge_expired_secrets

  def show
    path = RedmineChat::Sounds.file(params[:name])
    return render_404 unless path

    # The URL carries the file's version, so a new upload gets a new URL
    if params[:v] == RedmineChat::Sounds.version(params[:name])
      expires_in 1.year, public: false
    else
      expires_in 0, public: false
    end
    send_file path, type: RedmineChat::Sounds.content_type(path), disposition: 'inline'
  end

  def create
    upload = params[:sound]
    return render_errors(l(:error_chat_sound_format)) unless upload.respond_to?(:path)

    RedmineChat::Sounds.save(params[:name], upload)
    render json: state
  rescue RedmineChat::Sounds::Invalid => e
    render_errors(e.message)
  end

  def destroy
    RedmineChat::Sounds.remove(params[:name])
    render json: state
  end

  private

  def state
    { urls: RedmineChat::Sounds.urls(helpers) }
  end
end
