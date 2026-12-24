# frozen_string_literal: true

module Termpresenter
  # The original slide format: one .txt file is one page, spaces and line breaks
  # count, and the text fills the screen.
  module PlainText
    module_function

    def slide(text)
      lines = text.split("\n").map(&:rstrip)
      lines.shift while lines.first&.empty?
      lines.pop while lines.last&.empty?
      list = lines.size > 1 && lines[1].match?(/\A-\S/)
      rows = lines.each_with_index.map do |line, i|
        if list && i.zero? then Text.atoms(line, :heading)
        elsif line.match?(/\A-[^-\s]/) then Text.atoms("・", :bullet) + Text.atoms(line[1..])
        else Text.atoms(line)
        end
      end
      Slide.new([Block::Verbatim.new(0, rows)])
    end
  end
end
