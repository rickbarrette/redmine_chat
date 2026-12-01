#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Phones and browsers that get push notifications
class CreateChatPushSubscriptions < ActiveRecord::Migration[7.0]
  def change
    create_table :chat_push_subscriptions do |t|
      t.integer  :user_id, null: false
      t.string   :endpoint, null: false, limit: 1024
      # SHA-256 of the endpoint, to look it up (endpoints are too long to index whole)
      t.string   :endpoint_digest, null: false, limit: 64
      t.string   :p256dh, null: false
      t.string   :auth, null: false
      t.string   :user_agent
      t.datetime :last_used_at
      t.timestamps
    end
    add_index :chat_push_subscriptions, :user_id
    add_index :chat_push_subscriptions, :endpoint_digest, unique: true
  end
end
