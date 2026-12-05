#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

class CreateChatReminders < ActiveRecord::Migration[7.0]
  def change
    create_table :chat_reminders do |t|
      # Who gets it, and who set it (the same person, or someone who reminded them)
      t.integer  :user_id, null: false
      t.integer  :created_by_id, null: false
      t.text     :text_ciphertext
      t.datetime :due_at, null: false
      # pending (waiting to be sent), sent (waiting for Done or Snooze), done, cancelled
      t.string   :status, null: false, default: 'pending', limit: 10
      # Repeating: daily, weekdays, weekly:1,4 or monthly:15, at time_of_day (HH:MM) in time_zone
      t.string   :recurrence, limit: 30
      t.string   :time_of_day, limit: 5
      t.string   :time_zone, limit: 64
      # What it's about, if it was set from an issue or a chat message
      t.integer  :issue_id
      t.integer  :chat_message_id
      t.timestamps
    end
    add_index :chat_reminders, [:status, :due_at]
    add_index :chat_reminders, [:user_id, :status]
    add_index :chat_reminders, [:created_by_id, :status]
    add_index :chat_reminders, :issue_id
  end
end
