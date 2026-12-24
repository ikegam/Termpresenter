# frozen_string_literal: true

require "zlib"

module Termpresenter
  module Image
    # PNG decoder: every colour type, bit depth and interlacing the format has.
    class Png
      SIGNATURE = "\x89PNG\r\n\x1A\n".b
      CHANNELS = { 0 => 1, 2 => 3, 3 => 1, 4 => 2, 6 => 4 }.freeze
      DEPTHS = { 0 => [1, 2, 4, 8, 16], 2 => [8, 16], 3 => [1, 2, 4, 8], 4 => [8, 16], 6 => [8, 16] }.freeze
      ADAM7 = [[0, 0, 8, 8], [4, 0, 8, 8], [0, 4, 4, 8], [2, 0, 4, 4], [0, 2, 2, 4], [1, 0, 2, 2], [0, 1, 1, 2]].freeze

      def self.decode(bytes)
        new(bytes).decode
      end

      def self.encode(bitmap)
        stride = bitmap.width * 4
        rows = Array.new(bitmap.height) { |y| "\0".b << bitmap.data.byteslice(y * stride, stride) }.join
        header = [bitmap.width, bitmap.height, 8, 6, 0, 0, 0].pack("NNC5")
        chunks = [["IHDR", header], ["IDAT", Zlib.deflate(rows, 1)], ["IEND", ""]]
        SIGNATURE + chunks.map { |name, body| [body.bytesize].pack("N") + name + body + [Zlib.crc32(name + body)].pack("N") }.join
      end

      def initialize(bytes)
        @bytes = bytes
      end

      def decode
        idat = read_chunks
        raw = inflate(idat)
        out = "\0".b * (@width * @height * 4)
        at = 0
        passes = @interlaced ? ADAM7 : [[0, 0, 1, 1]]
        passes.each do |x0, y0, dx, dy|
          cols = (@width - x0 + dx - 1) / dx
          rows = (@height - y0 + dy - 1) / dy
          next if cols <= 0 || rows <= 0

          at = read_pass(raw, at, cols, rows) do |row, line|
            write_row(out, line, cols, y0 + (row * dy), x0, dx)
          end
        end
        Bitmap.new(@width, @height, out)
      rescue Zlib::Error, NoMethodError, TypeError, ArgumentError => e
        raise Error, "damaged PNG (#{e.class.name})"
      end

      private

      def read_chunks
        raise Error, "not a PNG file" unless @bytes.start_with?(SIGNATURE)

        idat = +"".b
        at = 8
        while at + 8 <= @bytes.bytesize
          length, type = @bytes.unpack("Na4", offset: at)
          body = @bytes.byteslice(at + 8, length)
          at += length + 12
          case type
          when "IHDR" then read_header(body)
          when "PLTE" then @palette = body.bytes.each_slice(3).to_a
          when "tRNS" then @transparency = body
          when "IDAT" then idat << body
          when "IEND" then break
          end
        end
        raise Error, "PNG has no header" unless @width

        idat
      end

      def read_header(body)
        @width, @height, @depth, @type, _, _, interlace = body.unpack("NNC5")
        Bitmap.check_size(@width, @height)
        raise Error, "invalid PNG header" unless DEPTHS[@type]&.include?(@depth)

        @interlaced = interlace == 1
        @channels = CHANNELS[@type]
      end

      # Inflates no more than the header promised, whatever the file contains.
      def inflate(idat)
        limit = ((@width * @channels * @depth / 8) + 16) * (@height + 8) * 2
        out = +"".b
        Zlib::Inflate.new.inflate(idat) do |chunk|
          out << chunk
          raise Error, "PNG holds more data than its size" if out.bytesize > limit
        end
        out
      end

      def read_pass(raw, at, cols, rows)
        bits = @channels * @depth
        stride = ((cols * bits) + 7) / 8
        step = [bits / 8, 1].max
        previous = Array.new(stride, 0)
        rows.times do |row|
          filter = raw.getbyte(at)
          line = raw.byteslice(at + 1, stride).bytes
          raise Error, "PNG ends early" if line.size < stride

          unfilter(filter, line, previous, step)
          yield row, line
          previous = line
          at += stride + 1
        end
        at
      end

      def unfilter(filter, line, up, step)
        i = 0
        size = line.size
        case filter
        when 0 then nil
        when 1
          i = step
          while i < size
            line[i] = (line[i] + line[i - step]) & 255
            i += 1
          end
        when 2
          while i < size
            line[i] = (line[i] + up[i]) & 255
            i += 1
          end
        when 3
          while i < size
            left = i < step ? 0 : line[i - step]
            line[i] = (line[i] + ((left + up[i]) >> 1)) & 255
            i += 1
          end
        when 4
          while i < size
            if i < step
              line[i] = (line[i] + up[i]) & 255
            else
              a = line[i - step]
              b = up[i]
              c = up[i - step]
              pa = (b - c).abs
              pb = (a - c).abs
              pc = (a + b - c - c).abs
              nearest = if pa <= pb && pa <= pc then a
                        elsif pb <= pc then b
                        else c
                        end
              line[i] = (line[i] + nearest) & 255
            end
            i += 1
          end
        else raise Error, "invalid PNG filter"
        end
      end

      def write_row(out, line, cols, y, x0, dx)
        at = ((y * @width) + x0) * 4
        if @depth == 8 && dx == 1 && (@type == 6 || (@type == 2 && !@transparency)) # nearly every photo
          bytes = line.pack("C*")
          bytes = bytes.gsub(/.../mn) { |rgb| rgb << 255 } if @type == 2
          out.bytesplice(at, bytes.bytesize, bytes)
          return
        end
        step = dx * 4
        samples = samples(line, cols)
        n = 0
        cols.times do
          r, g, b, a = pixel(samples, n)
          out.setbyte(at, r)
          out.setbyte(at + 1, g)
          out.setbyte(at + 2, b)
          out.setbyte(at + 3, a)
          at += step
          n += @channels
        end
      end

      def samples(line, cols)
        case @depth
        when 8 then line
        when 16 then line.each_slice(2).map { |high, low| (high << 8) | low }
        else
          mask = (1 << @depth) - 1
          per = 8 / @depth
          Array.new(cols) { |i| (line[i / per] >> (8 - @depth - (i % per * @depth))) & mask }
        end
      end

      def pixel(samples, n)
        case @type
        when 0
          value = samples[n]
          shade = level(value)
          [shade, shade, shade, key == [value] ? 0 : 255]
        when 2
          rgb = samples[n, 3]
          alpha = key == rgb ? 0 : 255
          [level(rgb[0]), level(rgb[1]), level(rgb[2]), alpha]
        when 3
          index = samples[n]
          [*@palette[index], @transparency&.getbyte(index) || 255]
        when 4
          shade = level(samples[n])
          [shade, shade, shade, level(samples[n + 1])]
        else
          [level(samples[n]), level(samples[n + 1]), level(samples[n + 2]), level(samples[n + 3])]
        end
      end

      # The colour that tRNS declares transparent.
      def key
        @key ||= @transparency ? @transparency.unpack("n*") : []
      end

      def level(value)
        case @depth
        when 8 then value
        when 16 then value >> 8
        else value * 255 / ((1 << @depth) - 1)
        end
      end
    end
  end
end
