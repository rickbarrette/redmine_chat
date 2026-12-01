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
  # Send and receive sounds an administrator uploads in the plugin's settings, for people who choose "Custom" in
  # My account. Kept in the files folder (files/redmine_chat/sounds), one file per sound.
  module Sounds
    class Invalid < StandardError; end

    NAMES = %w[send receive].freeze
    MAX_SIZE = 1.megabyte
    TYPES = { 'mp3' => 'audio/mpeg', 'wav' => 'audio/wav', 'ogg' => 'audio/ogg' }.freeze

    def self.dir
      File.join(RedmineChat.storage_dir, 'sounds')
    end

    def self.file(name)
      return unless NAMES.include?(name)

      TYPES.keys.map { |ext| File.join(dir, "#{name}.#{ext}") }.find { |path| File.file?(path) }
    end

    def self.any?
      NAMES.any? { |name| file(name) }
    end

    def self.content_type(path)
      TYPES[File.extname(path).delete('.')]
    end

    # Changes whenever the file does, for the URL, so browsers fetch a new sound and keep an old one for good
    def self.version(name)
      path = file(name)
      path ? File.mtime(path).to_i.to_s : nil
    end

    # Sound name => URL, for the ones uploaded
    def self.urls(helpers)
      NAMES.each_with_object({}) do |name, urls|
        version = version(name)
        urls[name] = helpers.chat_sound_path(name, v: version) if version
      end
    end

    # The format is read from the file itself, not trusted from its name
    def self.format_of(data)
      return 'wav' if data.start_with?('RIFF') && data[8, 4] == 'WAVE'
      return 'ogg' if data.start_with?('OggS')
      return 'mp3' if data.start_with?('ID3') || (data.getbyte(0) == 0xFF && (data.getbyte(1).to_i & 0xE0) == 0xE0)

      nil
    end

    def self.save(name, upload)
      raise Invalid, I18n.t(:error_chat_sound_unknown) unless NAMES.include?(name)
      raise Invalid, I18n.t(:error_chat_sound_too_big, max: '1 MB') if upload.size > MAX_SIZE

      data = File.binread(upload.path)
      format = format_of(data)
      raise Invalid, I18n.t(:error_chat_sound_format) unless format

      FileUtils.mkdir_p(dir)
      remove(name)
      path = File.join(dir, "#{name}.#{format}")
      File.binwrite("#{path}.tmp", data)
      File.rename("#{path}.tmp", path)
      path
    end

    def self.remove(name)
      TYPES.each_key { |ext| FileUtils.rm_f(File.join(dir, "#{name}.#{ext}")) }
    end
  end
end
