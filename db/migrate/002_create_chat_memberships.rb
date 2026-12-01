#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Who is in each conversation, and how far they've read
class CreateChatMemberships < ActiveRecord::Migration[7.0]
  def change
    create_table :chat_memberships do |t|
      t.integer :conversation_id, null: false
      t.integer :user_id, null: false
      t.integer :last_read_message_id, null: false, default: 0
      # Unread messages up to here have already been emailed
      t.integer :emailed_through_message_id, null: false, default: 0
      t.boolean :muted, null: false, default: false
      t.timestamps
    end
    add_index :chat_memberships, [:conversation_id, :user_id], unique: true
    add_index :chat_memberships, :user_id
  end
end
