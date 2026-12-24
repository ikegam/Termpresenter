# frozen_string_literal: true

module Termpresenter
  module Image
    MAX_PIXELS = 50_000_000

    # An RGBA image; data is a binary string of four bytes per pixel.
    class Bitmap
      attr_reader :width, :height, :data

      def initialize(width, height, data)
        Bitmap.check_size(width, height)
        raise Error, "image data is incomplete" if data.bytesize < width * height * 4

        @width = width
        @height = height
        @data = data
      end

      def self.check_size(width, height)
        return if width.positive? && height.positive? && width * height <= MAX_PIXELS

        raise Error, "unreasonable image size: #{width}x#{height}"
      end

      # The picture as a PNG file: the original one if it came as such.
      attr_writer :png

      def png
        @png ||= Png.encode(self)
      end

      # Resamples to exactly width x height, averaging the source pixels behind
      # each target pixel. Returns rows of [r, g, b, a], colour not premultiplied.
      def sample(width, height)
        columns = spans(@width, width)
        spans(@height, height).map do |rows|
          columns.map { |cols| average(cols, rows) }
        end
      end

      private

      SAMPLES = 4
      private_constant :SAMPLES

      # For each target pixel, up to SAMPLES source positions.
      def spans(source, target)
        Array.new(target) do |i|
          from = i * source / target
          upto = [((i + 1) * source / target), from + 1].max
          count = upto - from
          count <= SAMPLES ? (from...upto).to_a : Array.new(SAMPLES) { |n| from + (((2 * n) + 1) * count / (2 * SAMPLES)) }
        end
      end

      def average(cols, rows)
        r = g = b = a = 0
        rows.each do |y|
          base = y * @width
          cols.each do |x|
            at = (base + x) * 4
            alpha = @data.getbyte(at + 3)
            a += alpha
            r += @data.getbyte(at) * alpha
            g += @data.getbyte(at + 1) * alpha
            b += @data.getbyte(at + 2) * alpha
          end
        end
        return [0, 0, 0, 0] if a.zero?

        [r / a, g / a, b / a, a / (cols.size * rows.size)]
      end
    end
  end
end
