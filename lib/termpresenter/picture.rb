# frozen_string_literal: true

module Termpresenter
  # Draws an image as lines of [string, style] segments.
  class Picture
    RAMP = " .:-=+*#%@"

    def initialize(bitmap, caps)
      @bitmap = bitmap
      @caps = caps
      @backdrop = needs_backdrop? ? 255 : nil
    end

    # Largest size in cells with the right proportions.
    def fit(cols, rows)
      width, height = real? ? @caps.cell : [1, 2]
      scale = [(cols * width).fdiv(@bitmap.width), (rows * height).fdiv(@bitmap.height)].min
      [(@bitmap.width * scale / width).round.clamp(1, cols), (@bitmap.height * scale / height).round.clamp(1, rows)]
    end

    # Whether the terminal draws the picture, not we.
    def real?
      %i[kitty sixel].include?(@caps.images)
    end

    # What to send, with the cursor at the top left corner of the picture.
    def bytes(cols, rows)
      @bytes = nil unless @bytes_for == [cols, rows]
      @bytes_for = [cols, rows]
      @bytes ||= @caps.images == :kitty ? kitty(cols, rows) : sixel(cols, rows)
    end

    def render(cols, rows)
      return ramp(cols, rows) if @caps.mode == :ascii
      return blocks(cols, rows) if @caps.depth >= 8 && @caps.mode != :braille

      dither(cols, rows)
    end

    private

    # The terminal scales it; C=1 keeps the cursor and q=2 the terminal quiet.
    def kitty(cols, rows)
      png = @backdrop ? Image::Png.encode(on_paper) : @bitmap.png
      chunks = [png].pack("m0").scan(/.{1,4096}/)
      chunks.each_with_index.map do |chunk, i|
        control = "a=T,f=100,c=#{cols},r=#{rows},C=1,q=2," if i.zero?
        "\e_G#{control}m=#{i == chunks.size - 1 ? 0 : 1};#{chunk}\e\\"
      end.join
    end

    def on_paper
      pixels = @bitmap.sample(@bitmap.width, @bitmap.height).flatten(1)
      Image::Bitmap.new(@bitmap.width, @bitmap.height, pixels.flat_map { |pixel| [*flatten(pixel), 255] }.pack("C*"))
    end

    # A little short of the full height, so that no terminal scrolls.
    def sixel(cols, rows)
      width, height = @caps.cell
      pixels = @bitmap.sample(cols * width, [(rows * height) - 1, 1].max)
      Image::Sixel.encode(pixels.map { |row| row.map { |pixel| flatten(pixel) } })
    end

    # Dark line art on a transparent ground vanishes on a dark terminal; such
    # pictures get the white paper they were drawn for.
    def needs_backdrop?
      pixels = @bitmap.sample([@bitmap.width, 32].min, [@bitmap.height, 32].min).flatten(1)
      return false if pixels.all? { |p| p[3] > 250 }

      seen = pixels.select { |p| p[3] > 128 }
      !@caps.light && !seen.empty? && seen.sum { |p| luminance(p) } / seen.size < 90
    end

    def luminance((r, g, b))
      ((r * 299) + (g * 587) + (b * 114)) / 1000
    end

    # nil for a transparent pixel, else [r, g, b].
    def flatten(pixel)
      r, g, b, a = pixel
      if @backdrop
        rest = @backdrop * (255 - a)
        return [((r * a) + rest) / 255, ((g * a) + rest) / 255, ((b * a) + rest) / 255]
      end
      a < 96 ? nil : [r, g, b]
    end

    def blocks(cols, rows)
      @bitmap.sample(cols, rows * 2).each_slice(2).map do |upper, lower|
        atoms = upper.zip(lower).map { |top, bottom| block(flatten(top), flatten(bottom)) }
        Text.segments(atoms)
      end
    end

    def block(top, bottom)
      return Text::Atom.new(" ", "") unless top || bottom
      return Text::Atom.new("▀", color(38, top)) unless bottom
      return Text::Atom.new("▄", color(38, bottom)) unless top

      Text::Atom.new("▀", "#{color(38, top)};#{color(48, bottom)}")
    end

    def color(kind, rgb)
      @caps.depth == 24 ? "#{kind};2;#{rgb.join(";")}" : "#{kind};5;#{xterm(rgb)}"
    end

    def xterm(rgb)
      if rgb.max - rgb.min < 12
        gray = rgb.sum / 3
        return 16 if gray < 8
        return 231 if gray > 246

        return 232 + ((gray - 8) * 24 / 239)
      end
      r, g, b = rgb.map { |v| v < 48 ? 0 : [(v - 35) / 40, 5].min }
      16 + (36 * r) + (6 * g) + b
    end

    # How brightly each pixel should glow, 0 to 255.
    def glow(pixel)
      rgb = flatten(pixel) or return 0
      light = luminance(rgb)
      @caps.light ? 255 - light : light
    end

    def ramp(cols, rows)
      @bitmap.sample(cols, rows).map do |row|
        [[row.map { |pixel| RAMP[glow(pixel) * (RAMP.size - 1) / 255] }.join, :text]]
      end
    end

    # Floyd-Steinberg.
    def dither(cols, rows)
      mosaic = @caps.mosaic(0)
      width = cols * mosaic.cols
      height = rows * mosaic.rows
      values = @bitmap.sample(width, height).map { |row| row.map { |pixel| glow(pixel).to_f } }
      cells = Array.new(rows) { Array.new(cols, 0) }
      height.times do |y|
        row = values[y]
        below = values[y + 1]
        width.times do |x|
          on = row[x] >= 128
          error = row[x] - (on ? 255 : 0)
          cells[y / mosaic.rows][x / mosaic.cols] |= 1 << (((y % mosaic.rows) * mosaic.cols) + (x % mosaic.cols)) if on
          row[x + 1] += error * 0.4375 if x + 1 < width
          next unless below

          below[x - 1] += error * 0.1875 if x.positive?
          below[x] += error * 0.3125
          below[x + 1] += error * 0.0625 if x + 1 < width
        end
      end
      cells.map { |row| [[row.map { |bits| mosaic.glyph(bits) }.join, :text]] }
    end
  end
end
