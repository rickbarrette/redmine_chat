#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# The service worker's push handling. Public, like redmine_pwa's service worker: a browser fetches it even on the
# sign-in page, and it holds nothing about anyone.
class ChatServiceWorkerController < ApplicationController
  skip_before_action :check_if_login_required, :check_password_change, :check_twofa_activation, raise: false
  # Rails won't otherwise serve JavaScript to a plain GET; browsers only run a service worker from its own site
  skip_forgery_protection

  # Imported into redmine_pwa's service worker
  def push
    response.headers['Cache-Control'] = 'no-cache'
    render template: 'chat_service_worker/push', formats: [:js], content_type: 'text/javascript', layout: false
  end

  # Without redmine_pwa: a service worker of its own, for the chat pages
  def standalone
    response.headers['Cache-Control'] = 'no-cache'
    render js: "importScripts(#{push_script_url.to_json})\n", content_type: 'text/javascript'
  end

  private

  def push_script_url
    "#{chat_service_worker_push_path}?v=#{RedmineChat.version}"
  end
end
