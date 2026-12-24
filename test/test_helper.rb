# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "termpresenter"

module Helpers
  include Termpresenter

  def string(atoms)
    atoms.map(&:char).join
  end

  def plain(lines)
    lines.map { |line| line.map(&:first).join }
  end

  def markdown(text)
    Markdown.new(text, dir: "/tmp")
  end

  # Fonts that every machine has: square letters, one em wide if CJK.
  class BoxFonts
    def available? = true
    def mono = self
    def advance(char, bold: false) = Termpresenter::Text.char_width(char) * 0.5

    def each_bitmap(char, em_x, em_y, bold: false)
      width = (advance(char) * em_x).floor
      height = (em_y * 0.8).floor
      yield Termpresenter::Font::GlyphBitmap.new(0, -height, width, height, Array.new(width * height, 1.0)), 0.0
    end
  end

  class NoFonts < BoxFonts
    def available? = false
  end
end
