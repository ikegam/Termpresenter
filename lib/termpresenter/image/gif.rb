# frozen_string_literal: true

module Termpresenter
  module Image
    # GIF decoder. Shows the first frame; a slide is a still.
    class Gif
      def self.decode(bytes)
        new(bytes).decode
      end

      def initialize(bytes)
        @bytes = bytes
        @at = 0
      end

      def decode
        raise Error, "not a GIF file" unless @bytes.match?(/\AGIF8[79]a/n)

        width, height, flags = @bytes.unpack("vvC", offset: 6)
        Bitmap.check_size(width, height)
        @at = 13
        palette = read_palette(flags)
        transparent = nil
        loop do
          case byte
          when 0x21
            if byte == 0xF9
              block = sub_blocks
              transparent = block.getbyte(3) if block.getbyte(0).anybits?(1)
            else
              sub_blocks
            end
          when 0x2C then return frame(width, height, palette, transparent)
          else raise Error, "GIF has no image"
          end
        end
      rescue NoMethodError, TypeError, ArgumentError => e
        raise Error, "damaged GIF (#{e.class.name})"
      end

      private

      def byte
        value = @bytes.getbyte(@at)
        @at += 1
        value
      end

      def read_palette(flags)
        return unless flags.anybits?(0x80)

        size = 2 << (flags & 7)
        colors = @bytes.byteslice(@at, size * 3).bytes.each_slice(3).to_a
        @at += size * 3
        colors
      end

      def sub_blocks
        data = +"".b
        while (size = byte).positive?
          data << @bytes.byteslice(@at, size)
          @at += size
        end
        data
      end

      def frame(canvas_width, canvas_height, palette, transparent)
        left, top, width, height, flags = @bytes.unpack("v4C", offset: @at)
        Bitmap.check_size(width, height)
        @at += 9
        palette = read_palette(flags) || palette
        indexes = lzw(byte, sub_blocks, width * height)
        out = "\0".b * (canvas_width * canvas_height * 4)
        rows = flags.anybits?(0x40) ? interlaced(height) : (0...height).to_a
        rows.each_with_index do |y, row|
          next if top + y >= canvas_height

          width.times do |x|
            index = indexes[(row * width) + x]
            next if index.nil? || index == transparent || left + x >= canvas_width

            at = (((top + y) * canvas_width) + left + x) * 4
            r, g, b = palette[index]
            out.setbyte(at, r)
            out.setbyte(at + 1, g)
            out.setbyte(at + 2, b)
            out.setbyte(at + 3, 255)
          end
        end
        Bitmap.new(canvas_width, canvas_height, out)
      end

      def interlaced(height)
        [[0, 8], [4, 8], [2, 4], [1, 2]].flat_map { |from, step| (from...height).step(step).to_a }
      end

      def lzw(min_size, data, expected)
        clear = 1 << min_size
        stop = clear + 1
        base = Array.new(clear) { |i| [i] } + [nil, nil]
        table = base.dup
        size = min_size + 1
        previous = nil
        out = []
        buffer = bits = 0
        data.each_byte do |value|
          buffer |= value << bits
          bits += 8
          while bits >= size
            code = buffer & ((1 << size) - 1)
            buffer >>= size
            bits -= size
            return out if code == stop

            if code == clear
              table = base.dup
              size = min_size + 1
              previous = nil
              next
            end
            entry = table[code] || (previous + [previous.first])
            out.concat(entry)
            return out if out.size >= expected

            table << (previous + [entry.first]) if previous && table.size < 4096
            size += 1 if table.size == (1 << size) && size < 12
            previous = entry
          end
        end
        out
      end
    end
  end
end
