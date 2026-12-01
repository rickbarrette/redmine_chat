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
  # Message text is encrypted in the database (AES-256-GCM). The key is the REDMINE_CHAT_KEY environment variable,
  # or files/redmine_chat/chat.key (made on first use). It is never in the database, so backups and database
  # dumps can't read chat, and losing it loses the chat history: back it up with the files folder.
  #
  # To change keys, put the new key first and the old one after it, comma separated, in REDMINE_CHAT_KEY: new
  # messages use the first, and older ones are still read with the rest.
  module Crypto
    UNREADABLE = "⚠ This message can't be read: the chat key has changed".freeze

    def self.encrypt(text)
      encryptor.encrypt_and_sign(text.to_s)
    end

    def self.decrypt(ciphertext)
      encryptor.decrypt_and_verify(ciphertext)
    rescue ActiveSupport::MessageEncryptor::InvalidMessage, ActiveSupport::MessageVerifier::InvalidSignature
      UNREADABLE
    end

    def self.key_file
      File.join(RedmineChat.storage_dir, 'chat.key')
    end

    def self.key_source
      ENV['REDMINE_CHAT_KEY'].present? ? :env : :file
    end

    # Read once per process (the file never changes once made)
    def self.keys
      env = ENV['REDMINE_CHAT_KEY']
      return env.split(',').map { |k| Base64.strict_decode64(k.strip) } if env.present?

      @file_keys ||= {}
      @file_keys[key_file] ||= [Base64.strict_decode64(File.exist?(key_file) ? File.read(key_file).strip : create_key_file)]
    end

    def self.encryptor
      key_list = keys
      @encryptors ||= {}
      @encryptors[key_list] ||= begin
        main, *old = key_list.map { |k| k.byteslice(0, 32) }
        encryptor = ActiveSupport::MessageEncryptor.new(main, cipher: 'aes-256-gcm', serializer: JSON)
        old.each { |k| encryptor.rotate(k, cipher: 'aes-256-gcm', serializer: JSON) }
        encryptor
      end
    end

    def self.create_key_file
      FileUtils.mkdir_p(RedmineChat.storage_dir)
      key = Base64.strict_encode64(SecureRandom.bytes(32))
      File.open(key_file, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |f| f.write(key) }
      key
    rescue Errno::EEXIST
      File.read(key_file).strip
    end
  end
end
