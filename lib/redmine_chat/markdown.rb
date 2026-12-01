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
  # Message text as HTML, with Redmine's own CommonMark formatter and its sanitizing, so chat follows the same
  # rules as issues. Two differences for chat: a new line is a line break, and images become links so a message
  # can't make everyone's browser load a picture from somewhere else.
  module Markdown
    CONFIG = Redmine::WikiFormatting::CommonMark::PIPELINE_CONFIG.merge(
      commonmarker_render_options: Redmine::WikiFormatting::CommonMark::PIPELINE_CONFIG[:commonmarker_render_options].merge(hardbreaks: true)
    ).freeze

    IMAGES_AS_LINKS = Loofah::Scrubber.new do |node|
      next unless node.name == 'img'

      src = node['src'].to_s
      if src.match?(%r{\Ahttps?://}i)
        link = Nokogiri::XML::Node.new('a', node.document)
        link['href'] = src
        link['class'] = 'external'
        link.content = node['alt'].presence || src
        node.replace(link)
      else
        node.replace(Nokogiri::XML::Text.new(node['alt'].to_s, node.document))
      end
    end

    def self.to_html(text)
      return '' if text.blank?

      html = Redmine::WikiFormatting::CommonMark::MarkdownFilter.new(text, CONFIG).call
      fragment = Redmine::WikiFormatting::HtmlParser.parse(html)
      Redmine::WikiFormatting::CommonMark::SANITIZER.call(fragment)
      scrubbers = Redmine::WikiFormatting::CommonMark::SCRUBBERS
      fragment.scrub!(Loofah::Scrubber.new do |node|
        scrubbers.each do |s|
          result = s.scrub(node)
          break result if result == Loofah::Scrubber::STOP
          break if node.parent.nil?
        end
      end)
      fragment.scrub!(IMAGES_AS_LINKS)
      fragment.to_s.strip
    end

    # One line of plain text, for chat lists, notifications and toasts
    def self.to_text(text)
      Nokogiri::HTML5.fragment(to_html(text)).text.squish
    end
  end
end
