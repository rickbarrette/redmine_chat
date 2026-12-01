#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

module RedmineChat
  # Live updates use Rails' ActionCable, mounted at /chat/cable by the plugin's routes. Its "async" adapter passes
  # messages around inside the one Redmine server process, so nothing else (Redis) has to run. If Redmine ever runs
  # several server processes, add a config/cable.yml for the solid_cable adapter so they share messages through
  # the database (a cable.yml, when there is one, is used as it is).
  module Cable
    def self.configure
      # Rails would also mount it at /cable; the plugin's route (under Redmine's own path) replaces that
      Rails.application.config.action_cable.mount_path = nil

      # Runs once ActionCable loads, after Rails' own settings, or now if it has already loaded
      ActiveSupport.on_load(:action_cable) do
        self.cable = { 'adapter' => 'async' }.with_indifferent_access if cable.blank?
        self.connection_class = -> { RedmineChat::Connection }
        # The connection checks the page came from this site itself (see Connection#same_site?)
        self.disable_request_forgery_protection = true
        # Channel actions are tiny (typing, focus) and skip the database, so a small pool leaves the database
        # connections to the web requests
        self.worker_pool_size = 2
      end
    end
  end
end
