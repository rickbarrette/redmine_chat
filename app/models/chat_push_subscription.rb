#The MIT License (MIT)
#
#Copyright (c) 2026 rick barrette
#
#Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# A phone or browser that gets push notifications for someone
class ChatPushSubscription < ApplicationRecord
  belongs_to :user

  validates :endpoint, presence: true, length: { maximum: 1024 }, format: { with: %r{\Ahttps://} }
  validates :p256dh, :auth, presence: true, length: { maximum: 255 }

  def self.digest(endpoint)
    Digest::SHA256.hexdigest(endpoint.to_s)
  end

  # Saves a device for someone. A shared phone's subscription moves to whoever signed in last.
  def self.register(user, endpoint:, p256dh:, auth:, user_agent: nil)
    subscription = find_or_initialize_by(endpoint_digest: digest(endpoint))
    subscription.assign_attributes(user: user, endpoint: endpoint, p256dh: p256dh, auth: auth,
                                   user_agent: user_agent.to_s.truncate(255))
    subscription.save
    subscription
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  # The push service gave this device a new subscription. Another row may hold the new endpoint already (the page
  # registered it first): that one stays and this one goes.
  def renew(endpoint:, p256dh:, auth:)
    digest = self.class.digest(endpoint)
    if self.class.where(endpoint_digest: digest).where.not(id: id).exists?
      destroy
    else
      update(endpoint: endpoint, endpoint_digest: digest, p256dh: p256dh, auth: auth)
    end
  end

  # A short name for My account's device list, from the browser's user agent
  def device_name
    ua = user_agent.to_s
    os = { /iPhone|iPad/ => 'iPhone', /Android/ => 'Android', /Windows/ => 'Windows', /Mac OS X/ => 'Mac',
           /CrOS/ => 'Chromebook', /Linux/ => 'Linux' }.find { |re, _| ua.match?(re) }&.last
    browser = { /Edg\// => 'Edge', /Firefox\// => 'Firefox', /Chrome\// => 'Chrome', /Safari\// => 'Safari' }
              .find { |re, _| ua.match?(re) }&.last
    [browser, os].compact.join(' on ').presence || URI.parse(endpoint).host.to_s
  rescue URI::InvalidURIError
    ''
  end
end
