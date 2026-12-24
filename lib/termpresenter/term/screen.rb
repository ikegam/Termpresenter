# frozen_string_literal: true

module Termpresenter
  module Term
    # A grid of styled cells that sends the terminal only what changed, which is
    # what keeps a talk usable over a slow line.
    class Screen
      attr_reader :cols, :rows
      attr_accessor :theme, :reverse

      def initialize(cols, rows, theme, utf8: true)
        @theme = theme
        @utf8 = utf8
        @reverse = false
        @shown_images = []
        resize(cols, rows)
      end

      def resize(cols, rows)
        @cols = cols
        @rows = rows
        clear
        forget
      end

      def clear
        @images = []
        @chars = Array.new(@rows) { Array.new(@cols, " ") }
        @styles = Array.new(@rows) { Array.new(@cols, "") }
      end

      # Assume nothing about what the terminal shows; repaint it all.
      def forget
        @shown_chars = nil
      end

      # Puts segments on a row, clipped to the screen.
      def put(x, y, line)
        return if y.negative? || y >= @rows

        chars = @chars[y]
        styles = @styles[y]
        line.each do |string, style|
          style = place(x, y, style) && :text if style.is_a?(Placement)
          sgr = @theme.sgr(style)
          string.each_grapheme_cluster do |char|
            width = Text.char_width(char)
            next if width.zero?

            char = "?" * width unless @utf8 || char.ascii_only?
            return if x + width > @cols

            unless x.negative?
              split(chars, x)
              split(chars, x + width) if x + width < @cols
              if char.length == width && width > 1 && char.ascii_only?
                chars[x] = chars[x + 1] = "?"
              else
                chars[x] = char
                chars[x + 1] = nil if width == 2
              end
              styles[x] = sgr
              styles[x + 1] = sgr if width == 2
            end
            x += width
          end
        end
      end

      def fill(x, y, width, height, style = :text)
        height.times { |i| put(x, y + i, [[" " * width, style]]) }
      end

      # Takes the pictures off, to make room for a window.
      def hide_images
        @images = []
      end

      # The bytes that bring the terminal up to date.
      def flush
        out = +""
        changed = @images != @shown_images
        # Old pictures go by clearing the screen; kitty wants to be told as well.
        whole = @shown_chars.nil? || @shown_reverse != @reverse || (changed && !@shown_images.empty?)
        out << "\e_Ga=d,q=2\e\\" if whole && @kitty
        out << "\e[0m\e[2J" if whole
        current = nil
        @rows.times do |y|
          old_chars = whole ? nil : @shown_chars[y]
          old_styles = whole ? nil : @shown_styles[y]
          next if !whole && old_chars == @chars[y] && old_styles == @styles[y]

          at = nil
          @cols.times do |x|
            char = @chars[y][x] or next # the right half of a wide character
            style = @styles[y][x]
            if whole ? (char == " " && style.empty? && !@reverse) : unchanged?(x, y, char, style)
              next
            end

            out << "\e[#{y + 1};#{x + 1}H" unless at == x
            unless current == style
              out << "\e[0#{";#{style}" unless style.empty?}#{";7" if @reverse}m"
              current = style
            end
            out << char
            at = x + (@chars[y][x + 1].nil? && x + 1 < @cols ? 2 : 1)
          end
        end
        out << "\e[0m" if current
        @images.each { |x, y, image| out << "\e[#{y + 1};#{x + 1}H" << image.bytes } if whole || changed
        remember
        out.empty? ? out : "\e[?2026h#{out}\e[?2026l"
      end

      private

      # A picture that sticks out at the bottom would scroll the screen.
      def place(x, y, image)
        if y + image.rows < @rows && x + image.cols <= @cols
          @images << [x, y, image]
          @kitty ||= image.bytes.start_with?("\e_G")
        else
          put(x, y + 1, [["[#{image.label}]", :em]])
        end
        true
      end

      def unchanged?(x, y, char, style)
        return false unless @shown_chars[y][x] == char && @shown_styles[y][x] == style

        # A wide character is intact only if its right half is, too.
        x + 1 >= @cols || !@chars[y][x + 1].nil? || @shown_chars[y][x + 1].nil?
      end

      def remember
        @shown_chars = @chars.map(&:dup)
        @shown_styles = @styles.map(&:dup)
        @shown_reverse = @reverse
        @shown_images = @images
      end

      # Overwriting half of a wide character leaves a blank for the other half.
      def split(chars, x)
        return unless chars[x].nil? && x.positive?

        chars[x - 1] = " "
        chars[x] = " "
      end
    end
  end
end
