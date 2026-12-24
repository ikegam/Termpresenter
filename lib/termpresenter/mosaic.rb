# frozen_string_literal: true

module Termpresenter
  # Ways to build pixels out of characters. Each divides a cell into cols x rows
  # pixels; the glyph string is indexed by the bits of the pixels that are set,
  # counting left to right, then top to bottom.
  class Mosaic
    attr_reader :name, :cols, :rows

    def initialize(name, cols, rows, glyphs)
      @name = name
      @cols = cols
      @rows = rows
      @glyphs = glyphs.freeze
      freeze
    end

    def glyph(bits)
      @glyphs[bits]
    end

    sextants = Array.new(64) do |n|
      case n
      when 0 then " "
      when 21 then "▌"
      when 42 then "▐"
      when 63 then "█"
      else [0x1FB00 + n - 1 - (n > 21 ? 1 : 0) - (n > 42 ? 1 : 0)].pack("U")
      end
    end

    dots = [0x01, 0x08, 0x02, 0x10, 0x04, 0x20, 0x40, 0x80]
    braille = Array.new(256) do |n|
      n.zero? ? " " : [0x2800 + dots.each_with_index.sum { |dot, i| n[i] * dot }].pack("U")
    end

    ALL = [
      # The four characters of pbmtoascii, which drew TermPresenter 1.0.
      new(:ascii, 1, 2, [" ", '"', "o", "M"]),
      new(:half, 1, 2, [" ", "▀", "▄", "█"]),
      new(:quad, 2, 2, " ▘▝▀▖▌▞▛▗▚▐▜▄▙▟█".chars),
      new(:sextant, 2, 3, sextants),
      new(:braille, 2, 4, braille)
    ].to_h { |mosaic| [mosaic.name, mosaic] }.freeze

    def self.[](name)
      ALL.fetch(name)
    end
  end
end
