# frozen_string_literal: true

module Termpresenter
  # Draws text larger than one cell, as mosaics.
  class BigText
    PITCH = 1.14     # line spacing, in ems
    BASELINE = 0.90  # from the top of the line, in ems
    THRESHOLD = 0.45 # coverage at which a pixel is on
    BOLD = %i[heading strong].freeze

    # With a grid, characters stand in columns as they do in a terminal.
    def initialize(fonts, caps, grid: false)
      @fonts = fonts
      @grid = grid
      @caps = caps
    end

    # Smallest em, in rows, at which text stays legible. Kanji need more pixels.
    def smallest(atoms)
      pixels = atoms.all? { |atom| atom.char.ascii_only? } ? (@grid ? 10 : 8) : kanji_pixels
      finest = @caps.mode == :auto ? @caps.mosaic(0) : Mosaic[@caps.mode]
      pixels.fdiv(finest.rows)
    end

    # Where plain kanji are no alternative, rough ones are better than none.
    def kanji_pixels
      @caps.printable?("漢") ? 13 : 10
    end
    private :kanji_pixels

    # Width of an atom in columns for an em of the given number of rows.
    def width(atom, em)
      advance(atom) * em * 2
    end

    # Rows that a number of lines take.
    def rows(count, em)
      (count * PITCH * em).ceil
    end

    # Lines of atoms to lines of [string, style] segments.
    def render(lines, em)
      mosaic = @caps.mosaic(em)
      em_y = (em * mosaic.rows).round
      em_x = em_y * 2.0 * mosaic.cols / mosaic.rows
      cols = lines.map { |line| line.sum { |atom| width(atom, em) }.ceil + 1 }.max || 0
      canvas = Canvas.new(cols, rows(lines.size, em), mosaic)
      lines.each_with_index do |line, i|
        baseline = ((i * PITCH) + BASELINE) * em * mosaic.rows
        pen = 0.0
        line.each do |atom|
          @fonts.each_bitmap(atom.char, em_x, em_y, bold: bold?(atom)) do |bitmap, offset|
            canvas.draw(bitmap, (pen + (offset * em_x)).round, baseline.round, atom.style)
          end
          pen += advance(atom) * em_x
        end
      end
      canvas.to_lines
    end

    private

    def bold?(atom)
      BOLD.include?(atom.style)
    end

    def advance(atom)
      return Text.char_width(atom.char) * grid_unit if @grid

      # Spaces indent; proportional ones are too thin to do that.
      atom.char == " " ? 0.4 : @fonts.advance(atom.char, bold: bold?(atom))
    end

    def grid_unit
      @grid_unit ||= [@fonts.advance("0"), 0.5].max
    end

    # One bit per pixel, one style per cell.
    class Canvas
      def initialize(cols, rows, mosaic)
        @cols = cols
        @rows = rows
        @mosaic = mosaic
        @bits = Array.new(cols * rows, 0)
        @styles = Array.new(cols * rows)
      end

      def draw(bitmap, pen, baseline, style)
        across = @mosaic.cols
        down = @mosaic.rows
        i = 0
        bitmap.height.times do |row|
          y = baseline + bitmap.top + row
          bitmap.width.times do |col|
            covered = bitmap.coverage[i] >= THRESHOLD
            i += 1
            next unless covered

            x = pen + bitmap.left + col
            next if x.negative? || y.negative? || x >= @cols * across || y >= @rows * down

            cell = ((y / down) * @cols) + (x / across)
            @bits[cell] |= 1 << (((y % down) * across) + (x % across))
            @styles[cell] = style
          end
        end
      end

      def to_lines
        @bits.each_slice(@cols).zip(@styles.each_slice(@cols)).map do |bits, styles|
          last = bits.rindex(&:positive?) or next []
          atoms = Array.new(last + 1) { |x| Text::Atom.new(@mosaic.glyph(bits[x]), styles[x]) }
          # A blank has no colour of its own; let it join its neighbour.
          style = atoms.find(&:style).style
          atoms.each { |atom| atom.style ? style = atom.style : atom.style = style }
          Text.segments(atoms)
        end
      end
    end
  end
end
