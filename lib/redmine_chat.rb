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
  DEFAULTS = {
    # Secret messages are wiped (text and files) this many hours after they're sent
    'secret_hours' => '24',
    # Unread messages are emailed after this many minutes (0: never)
    'email_delay_minutes' => '15',
    # Reminders for a day without a time ("tomorrow", "friday"), and the Tomorrow snooze, go off at this time
    'reminder_time' => '08:00'
  }.freeze

  # Per-person choices kept in their preferences (My account)
  SOUNDS = %w[beep retro custom off].freeze
  EMAIL_MODES = %w[no_push always never].freeze

  def self.setup
    RedmineChat::Hooks
    RedmineChat::DocsHookListener
    User.include RedmineChat::UserPatch
    UserPreference.include RedmineChat::UserPreferencePatch
    RedmineChat::Cable.configure
  end

  def self.settings
    DEFAULTS.merge((Setting.plugin_redmine_chat || {}).to_h.compact_blank)
  end

  def self.version
    Redmine::Plugin.find(:redmine_chat).version
  end

  def self.secret_lifetime
    settings['secret_hours'].to_i.clamp(1, 24 * 30).hours
  end

  def self.email_delay
    settings['email_delay_minutes'].to_i.clamp(0, 24 * 60).minutes
  end

  # Keys live next to the attachments (files/), never in the database, so a database dump can't read chat
  def self.storage_dir
    File.join(Attachment.storage_path, 'redmine_chat')
  end

  def self.allowed?(user)
    user.is_a?(User) && user.logged? && user.active? && user.allowed_to_globally?(:use_chat)
  end

  # Everyone who can chat: admins, and active users with a role that has the permission
  def self.users
    scope = User.active.where(type: 'User')
    roles = Role.all.select { |role| role.has_permission?(:use_chat) }
    return scope if roles.any? { |role| role.builtin == Role::BUILTIN_NON_MEMBER }

    members = Member.joins(:member_roles, :project).where(member_roles: { role_id: roles.map(&:id) })
                    .where.not(projects: { status: Project::STATUS_ARCHIVED }).select(:user_id)
    scope.where(admin: true).or(scope.where(id: members))
  end

  def self.pwa?
    Redmine::Plugin.installed?(:redmine_pwa)
  end

  # Push notifications are sent by redmine_pwa; without it, only the open tab notifies (and email)
  def self.push?
    pwa?
  end
end
