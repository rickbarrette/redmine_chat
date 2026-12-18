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
  class Hooks < Redmine::Hook::ViewListener
    # Every page, for people who can chat: the chat bubble, popups and the unread count
    def view_layouts_base_html_head(context = {})
      RedmineChat::PushHandover.run
      user = User.current
      return '' unless RedmineChat.allowed?(user)

      RedmineChat::Reminders::Ticker.ensure_running
      controller = context[:controller]
      safe_join([
        javascript_tag("window.RedmineChat = #{chat_config(user, controller).to_json};"),
        stylesheet_link_tag('chat', plugin: :redmine_chat),
        javascript_include_tag('actioncable', 'chat', plugin: :redmine_chat)
      ])
    end

    # The issue page: "Discuss" opens the issue's group chat
    render_on :view_issues_show_description_bottom, partial: 'redmine_chat/discuss'
    # Any plugin's "Send to…" link, for a page or document it names:
    #   call_hook(:view_send_to_links, url: some_path, title: 'Estimate #1068', permissions: [:view_customers])
    render_on :view_send_to_links, partial: 'redmine_chat/send_to'
    # My account: email, sound and quiet hours (redmine_pwa lists the devices that get notifications)
    render_on :view_my_account_preferences, partial: 'redmine_chat/my_account'

    # redmine_pwa's service worker shows chat's push notifications with this script
    def pwa_service_worker_scripts(_context = {})
      "#{chat_service_worker_push_path}?v=#{RedmineChat.version}"
    end

    # redmine_pwa: long-press the app icon for Chat. Third, after New issue and My issues: Android only shows three
    def pwa_manifest_shortcuts(_context = {})
      { name: l(:label_chat), url: chat_path, position: 2 }
    end

    private

    def chat_config(user, controller)
      {
        userId: user.id,
        userName: user.name,
        cable: "#{Redmine::Utils.relative_url_root}/chat/cable",
        pwa: RedmineChat.pwa?,
        impersonating: controller&.session&.[](:true_user_id).present?,
        sound: user.pref.chat_sound,
        soundUrls: RedmineChat::Sounds.urls(self),
        reactions: ChatReaction::EMOJI,
        secretHours: (RedmineChat.secret_lifetime / 1.hour).to_i,
        editMinutes: (ChatMessage::EDIT_WINDOW / 1.minute).to_i,
        maxSize: Setting.attachment_max_size.to_i.kilobytes,
        urls: chat_urls,
        labels: chat_labels
      }
    end

    def chat_urls
      {
        page: chat_path,
        conversationPage: chat_conversation_page_path(id: ':id').sub('%3Aid', ':id'),
        conversations: chat_conversations_path,
        conversation: chat_conversation_path(id: ':id').sub('%3Aid', ':id'),
        messages: chat_messages_path(conversation_id: ':id').sub('%3Aid', ':id'),
        read: chat_conversation_read_path(id: ':id').sub('%3Aid', ':id'),
        mute: chat_conversation_mute_path(id: ':id').sub('%3Aid', ':id'),
        members: chat_conversation_members_path(id: ':id').sub('%3Aid', ':id'),
        membership: chat_conversation_membership_path(id: ':id').sub('%3Aid', ':id'),
        message: chat_message_path(id: ':id').sub('%3Aid', ':id'),
        reveal: chat_message_reveal_path(id: ':id').sub('%3Aid', ':id'),
        reactions: chat_message_reactions_path(id: ':id').sub('%3Aid', ':id'),
        messageIssue: chat_message_issue_path(id: ':id').sub('%3Aid', ':id'),
        updates: chat_updates_path,
        users: chat_users_path,
        issues: chat_issues_path,
        search: chat_search_path,
        issue: issue_path(id: ':id').sub('%3Aid', ':id'),
        uploads: chat_uploads_path,
        reminders: chat_reminders_path,
        reminderAct: chat_reminder_act_path(id: ':id').sub('%3Aid', ':id')
      }
    end

    LABELS = %i[
      label_chat_show_people label_chat_you label_chat_mentioned_you label_chat_actions label_chat_react
      label_chat_reply_to label_chat_replying_to label_chat_send_to_issue label_chat_find_issue label_chat_sent_to_issue
      label_chat_send_to label_chat_send_to_search label_chat_send_to_note label_chat_send_to_no_access
      label_chat_send_to_sent label_chat_send_to_nobody label_chat_no_issues label_chat_no_notes label_chat_new_messages
      label_chat_edit label_chat_editing label_chat_edited label_chat_record_voice label_chat_recording label_chat_cancel
      error_chat_mic_blocked label_chat_voice_message label_chat_online label_chat_search_messages label_chat_search_none
      label_chat_search_more label_chat_searching
      label_chat_loading label_chat_load_failed label_chat_try_again
      label_chat label_chat_new label_chat_search label_chat_no_conversations label_chat_pick_conversation
      label_chat_start label_chat_group_name label_chat_people label_chat_send label_chat_message_placeholder
      label_chat_secret_placeholder label_chat_secret_message label_chat_secret_on label_chat_reveal
      label_chat_revealed_by label_chat_secret_expired label_chat_secret_expires label_chat_deleted
      label_chat_delete label_chat_delete_confirm label_chat_typing label_chat_typing_many label_chat_seen
      label_chat_seen_by label_chat_load_older label_chat_add_people label_chat_rename label_chat_mute
      label_chat_unmute label_chat_leave label_chat_leave_confirm label_chat_open_page label_chat_close
      label_chat_back label_chat_attach label_chat_take_photo label_chat_remove label_chat_uploading
      label_chat_shrinking label_chat_members label_chat_open_issue label_chat_today label_chat_yesterday
      label_chat_notifications_enable label_chat_notifications_on label_chat_notifications_blocked
      label_chat_notifications_ios label_chat_offline label_chat_files label_chat_secret_files
      error_chat_send_failed error_chat_too_big label_chat_new_message
      label_chat_reminders label_chat_remind_me label_chat_reminder_when label_chat_reminder_when_placeholder
      label_chat_reminder_note label_chat_reminder_set_button label_chat_reminder_set_ok label_chat_reminder_in_20m
      label_chat_reminder_in_1h label_chat_reminder_in_3h label_chat_reminder_tomorrow label_chat_reminder_monday
      label_chat_reminder_snooze_10m label_chat_reminder_snooze_1h_short label_chat_reminder_snooze_tomorrow
      label_chat_reminder_done label_chat_reminder_stop label_chat_reminder_cancel label_chat_reminder_cancelled
      label_chat_reminder_finished label_chat_reminder_went_off label_chat_reminder_snoozed label_chat_reminder_stopped
      label_chat_reminder_for label_chat_reminder_go_to_message label_chat_reminder_placeholder label_chat_reminder_yours
    ].freeze

    def chat_labels
      LABELS.to_h { |key| [key.to_s.sub(/\A(label|error)_chat_?/, '').presence&.camelize(:lower) || 'chat', l(key)] }
    end
  end
end
