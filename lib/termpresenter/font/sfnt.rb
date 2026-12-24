# frozen_string_literal: true

module Termpresenter
  module Font
    # An OpenType/TrueType font file, or one face of a collection.
    class Sfnt
      attr_reader :path, :units_per_em

      def initialize(path, index = 0)
        @path = path
        @data = File.binread(path)
        @tables = directory(index)
        head = table("head")
        @units_per_em = head.unpack1("n", offset: 18).to_f
        @glyph_count = table("maxp").unpack1("n", offset: 4)
        @advances = table("hhea").unpack1("n", offset: 34)
        @hmtx = table("hmtx")
        @outlines = outlines(head)
        @cmap = Cmap.new(table("cmap"))
        @contours = {}
        @data = nil # the tables above are copies; let the file go
      rescue SystemCallError => e
        raise Error, "cannot read font: #{e.message}"
      rescue NoMethodError, TypeError, ArgumentError, KeyError, RangeError
        raise Error, "not a usable font: #{path}"
      end

      # Glyph index, or nil when the font has no such character.
      def glyph(codepoint)
        gid = @cmap[codepoint]
        gid unless gid.nil? || gid.zero?
      end

      # Advance width in ems.
      def advance(gid)
        @hmtx.unpack1("n", offset: [gid, @advances - 1].min * 4) / @units_per_em
      end

      def contours(gid)
        @contours[gid] ||= begin
          @outlines.contours(gid)
        rescue NoMethodError, TypeError, ArgumentError
          [] # a damaged glyph should not end the talk
        end
      end

      private

      def directory(index)
        start = 0
        if @data.start_with?("ttcf")
          count = @data.unpack1("N", offset: 8)
          raise Error, "#{path} has no face #{index}" unless index.between?(0, count - 1)

          start = @data.unpack1("N", offset: 12 + (index * 4))
        end
        unless ["\0\1\0\0".b, "OTTO".b, "true".b].include?(@data.byteslice(start, 4))
          raise Error, "not a TrueType or OpenType font: #{path}"
        end

        count = @data.unpack1("n", offset: start + 4)
        Array.new(count) { |i| @data.unpack("a4NNN", offset: start + 12 + (i * 16)) }
             .to_h { |tag, _, offset, length| [tag, [offset, length]] }
      end

      def table(tag)
        offset, length = @tables[tag]
        raise Error, "#{path} has no #{tag} table" unless offset

        @data.byteslice(offset, length)
      end

      def outlines(head)
        if @tables.key?("CFF ") then Cff.new(table("CFF "))
        elsif @tables.key?("glyf")
          Glyf.new(table("glyf"), table("loca"), count: @glyph_count,
                                                 long: head.unpack1("n", offset: 50) == 1)
        else
          raise Error, "#{path} has no outlines"
        end
      end

      # Character to glyph mapping (formats 4 and 12, which is all that matters).
      class Cmap
        PREFERENCE = [[3, 10], [0, 6], [0, 4], [3, 1], [0, 3], [0, 2], [0, 1], [0, 0]].freeze

        def initialize(data)
          @data = data
          records = Array.new(data.unpack1("n", offset: 2)) { |i| data.unpack("nnN", offset: 4 + (i * 8)) }
          _, _, @start = PREFERENCE.lazy.filter_map { |id| records.find { |r| r[0, 2] == id } }.first
          raise Error, "font has no Unicode character map" unless @start

          @format = data.unpack1("n", offset: @start)
          case @format
          when 4 then read_segments
          when 12 then read_groups
          else raise Error, "unsupported character map format #{@format}"
          end
        end

        def [](code)
          i = @ends.bsearch_index { |last| last >= code }
          return if i.nil? || @starts[i] > code
          return @glyphs[i] + code - @starts[i] if @format == 12
          return (code + @deltas[i]) & 0xFFFF if @ranges[i].zero?

          at = @range_start + (i * 2) + @ranges[i] + ((code - @starts[i]) * 2)
          gid = @data.unpack1("n", offset: at)
          gid.nil? || gid.zero? ? nil : (gid + @deltas[i]) & 0xFFFF
        end

        private

        def read_segments
          count = @data.unpack1("n", offset: @start + 6) / 2
          at = @start + 14
          @ends = @data.unpack("n#{count}", offset: at)
          @starts = @data.unpack("n#{count}", offset: at + (count * 2) + 2)
          @deltas = @data.unpack("n#{count}", offset: at + (count * 4) + 2)
          @range_start = at + (count * 6) + 2
          @ranges = @data.unpack("n#{count}", offset: @range_start)
        end

        def read_groups
          count = @data.unpack1("N", offset: @start + 12)
          @starts, @ends, @glyphs = @data.unpack("N#{count * 3}", offset: @start + 16).each_slice(3).to_a.transpose
        end
      end
    end
  end
end
