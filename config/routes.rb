#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

RedmineApp::Application.routes.draw do
  # Live updates (ActionCable), under Redmine's own path
  mount ActionCable.server => '/chat/cable'

  get 'chat', to: 'chat#index', as: :chat
  get 'chat/c/:id', to: 'chat#index', as: :chat_conversation_page
  get 'chat/updates', to: 'chat#updates', as: :chat_updates
  get 'chat/users', to: 'chat#users', as: :chat_users
  get 'chat/issues', to: 'chat#issues', as: :chat_issues
  get 'chat/search', to: 'chat#search', as: :chat_search
  post 'chat/issues/:issue_id/discuss', to: 'chat#discuss', as: :chat_discuss_issue

  get 'chat/conversations', to: 'chat_conversations#index', as: :chat_conversations
  post 'chat/conversations', to: 'chat_conversations#create'
  get 'chat/conversations/:id', to: 'chat_conversations#show', as: :chat_conversation
  patch 'chat/conversations/:id', to: 'chat_conversations#update'
  post 'chat/conversations/:id/members', to: 'chat_conversations#add_members', as: :chat_conversation_members
  delete 'chat/conversations/:id/membership', to: 'chat_conversations#leave', as: :chat_conversation_membership
  post 'chat/conversations/:id/read', to: 'chat_conversations#read', as: :chat_conversation_read
  post 'chat/conversations/:id/mute', to: 'chat_conversations#mute', as: :chat_conversation_mute

  get 'chat/conversations/:conversation_id/messages', to: 'chat_messages#index', as: :chat_messages
  post 'chat/conversations/:conversation_id/messages', to: 'chat_messages#create'
  post 'chat/messages/:id/reveal', to: 'chat_messages#reveal', as: :chat_message_reveal
  delete 'chat/messages/:id', to: 'chat_messages#destroy', as: :chat_message
  patch 'chat/messages/:id', to: 'chat_messages#update'
  post 'chat/messages/:id/reactions', to: 'chat_messages#react', as: :chat_message_reactions
  post 'chat/messages/:id/issue', to: 'chat_messages#send_to_issue', as: :chat_message_issue

  # Reminders: set one (from an issue or a chat message), the bot's buttons, and the notification's buttons
  get 'chat/reminders', to: 'chat_reminders#index', as: :chat_reminders
  post 'chat/reminders', to: 'chat_reminders#create'
  post 'chat/reminders/notification', to: 'chat_reminder_actions#create', as: :chat_reminder_notification
  post 'chat/reminders/:id/act', to: 'chat_reminders#act', as: :chat_reminder_act

  post 'chat/uploads', to: 'chat_uploads#create', as: :chat_uploads

  # Custom send and receive sounds (uploaded in the plugin's settings)
  get 'chat/sounds/:name', to: 'chat_sounds#show', as: :chat_sound, constraints: { name: /send|receive/ }, format: false
  post 'chat/sounds/:name', to: 'chat_sounds#create', constraints: { name: /send|receive/ }, format: false
  delete 'chat/sounds/:name', to: 'chat_sounds#destroy', constraints: { name: /send|receive/ }, format: false

  # This device (by its push endpoint), or one picked from My account's list
  post 'chat/push_subscriptions', to: 'chat_push_subscriptions#create', as: :chat_push_subscriptions
  delete 'chat/push_subscriptions', to: 'chat_push_subscriptions#destroy'
  # From the service worker when the push service replaced this device's subscription
  post 'chat/push_subscriptions/renew', to: 'chat_push_subscription_renewals#create', as: :chat_push_subscription_renew
  delete 'chat/push_subscriptions/:id', to: 'chat_push_subscriptions#remove', as: :chat_push_subscription

  # Push notification handling for the service worker: imported by redmine_pwa's, or registered on its own
  get 'chat/service-worker-push.js', to: 'chat_service_worker#push', as: :chat_service_worker_push, format: false
  get 'chat/sw.js', to: 'chat_service_worker#standalone', as: :chat_service_worker, format: false
end
