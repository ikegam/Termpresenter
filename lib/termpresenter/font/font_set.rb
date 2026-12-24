# frozen_string_literal: true

module Termpresenter
  module Font
    # The regular and bold fonts of a talk, plus stand-ins for missing glyphs.
    # Fonts load on first use, so slides without big text stay instant.
    class FontSet
      MAX_CACHED = 4000

      def initialize(name: nil, mono: false)
        @name = name
        @mono = mono
        @faces = {}
        @glyphs = {}
        @bitmaps = {}
      end

      def available?
        !face(false).nil?
      end

      # The fonts for code and tables.
      def mono
        @mono ? self : @mono_set ||= FontSet.new(mono: true)
      end

      # Width in ems.
      def advance(char, bold: false)
        char.each_codepoint.sum do |code|
          next 0.0 if code == 0x200D || code.between?(0xFE00, 0xFE0F)

          font, gid = glyph(code, bold)
          font ? font.advance(gid) : missing_advance(code)
        end
      end

      # Yields a bitmap and pen offset (in ems) for each part of a grapheme.
      def each_bitmap(char, em_x, em_y, bold: false)
        pen = 0.0
        char.each_codepoint do |code|
          next if code == 0x200D || code.between?(0xFE00, 0xFE0F)

          font, gid = glyph(code, bold)
          yield bitmap(font, gid, em_x, em_y, code), pen
          pen += font ? font.advance(gid) : missing_advance(code)
        end
      end

      private

      def face(bold)
        @faces.fetch(bold) do
          @faces[bold] = @name ? Finder.load(@name, bold: bold) : Finder.default(bold: bold, mono: @mono)
        end
      end

      def glyph(code, bold)
        @glyphs.fetch([code, bold]) do |key|
          @glyphs[key] = lookup(code, bold)
        end
      end

      def lookup(code, bold)
        [face(bold), face(false), *@fallbacks].compact.each do |font|
          gid = font.glyph(code)
          return [font, gid] if gid
        end
        return if code <= 0x20 || !(font = Finder.covering(code))

        (@fallbacks ||= []) << font
        [font, font.glyph(code)]
      end

      def bitmap(font, gid, em_x, em_y, code)
        key = [font, gid || code, em_x, em_y]
        @bitmaps.clear if @bitmaps.size > MAX_CACHED
        @bitmaps[key] ||=
          if font
            units = font.units_per_em
            Rasterizer.render(font.contours(gid), em_x / units, em_y / units)
          else
            Rasterizer.render(missing_box(code), em_x, em_y)
          end
      end

      def missing_advance(code)
        Text.codepoint_width([code].pack("U")) * 0.5
      end

      def missing_box(code)
        right = missing_advance(code) - 0.06
        return [] if right <= 0.1 || code == 0x20 || code == 0x3000

        [[0.06, 0, right, 0, right, 0.75, 0.06, 0.75],
         [0.12, 0.06, 0.12, 0.69, right - 0.06, 0.69, right - 0.06, 0.06]]
      end
    end
  end
end
