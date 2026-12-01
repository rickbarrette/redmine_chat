#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A direct message between two people, or a group chat (optionally about an issue)
class CreateChatConversations < ActiveRecord::Migration[7.0]
  def change
    create_table :chat_conversations do |t|
      t.string   :kind, null: false, default: 'group', limit: 10
      t.string   :name
      t.integer  :issue_id
      # "<lower user id>:<higher user id>", so two people have one direct conversation
      t.string   :direct_key, limit: 40
      t.integer  :created_by_id
      t.datetime :last_message_at
      t.timestamps
    end
    add_index :chat_conversations, :direct_key, unique: true
    add_index :chat_conversations, :issue_id
  end
end
