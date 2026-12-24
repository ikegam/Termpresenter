# frozen_string_literal: true

module Termpresenter
  module Image
    # Encodes pixels as sixels, the picture format of DEC terminals that foot,
    # xterm, mlterm, WezTerm and others still understand.
    class Sixel
      LEVELS = [6, 7, 6].freeze # 252 colours; terminals offer 256
      STEPS = LEVELS.map { |n| Array.new(n) { |i| i * 255.0 / (n - 1) } }.freeze

      # rows of [r, g, b], or nil where the picture is transparent.
      def self.encode(rows)
        new(rows).encode
      end

      def initialize(rows)
        @rows = rows
        @height = rows.size
        @width = rows.first.size
      end

      def encode
        out = +"\eP0;1;0q\"1;1;#{@width};#{@height}"
        indexes = dither
        indexes.flatten.uniq.compact.sort.each { |index| out << define(index) }
        indexes.each_slice(6) { |band| out << encode_band(band) << "-" }
        out.chop << "\e\\"
      end

      private

      def define(index)
        g, b = [index / LEVELS[2] % LEVELS[1], index % LEVELS[2]]
        r = index / LEVELS[2] / LEVELS[1]
        percent = [r, g, b].zip(LEVELS).map { |value, n| (value * 100.0 / (n - 1)).round }
        "##{index};2;#{percent.join(";")}"
      end

      # Floyd-Steinberg to the fixed palette.
      def dither
        carry = Array.new((@width + 2) * 3, 0.0)
        @rows.map do |row|
          following = Array.new((@width + 2) * 3, 0.0)
          x = -1
          row.map do |pixel|
            x += 1
            next unless pixel

            index = 0
            channel = 0
            while channel < 3
              at = ((x + 1) * 3) + channel
              value = pixel[channel] + carry[at]
              value = value.clamp(0.0, 255.0)
              last = LEVELS[channel] - 1
              level = ((value * last / 255) + 0.5).to_i
              error = value - STEPS[channel][level]
              carry[at + 3] += error * 0.4375 if x + 1 < @width
              following[at - 3] += error * 0.1875
              following[at] += error * 0.3125
              following[at + 3] += error * 0.0625
              index = (index * LEVELS[channel]) + level
              channel += 1
            end
            index
          end.tap { carry = following }
        end
      end

      def encode_band(band)
        colors = {}
        band.each_with_index do |row, y|
          bit = 1 << y
          row.each_with_index do |index, x|
            (colors[index] ||= Array.new(@width, 0))[x] |= bit if index
          end
        end
        colors.map { |index, bits| "##{index}#{run_lengths(bits)}" }.join("$")
      end

      def run_lengths(bits)
        bits.pop while bits.last == 0
        bits.chunk_while { |a, b| a == b }.map do |run|
          char = (63 + run.first).chr
          run.size > 3 ? "!#{run.size}#{char}" : char * run.size
        end.join
      end
    end
  end
end
