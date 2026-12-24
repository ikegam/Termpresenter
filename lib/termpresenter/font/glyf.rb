# frozen_string_literal: true

module Termpresenter
  module Font
    # Outlines from the "glyf" table of TrueType fonts (IPA, Liberation...).
    class Glyf
      CURVE_STEPS = 6
      MAX_DEPTH = 6

      def initialize(glyf, loca, long:, count:)
        @glyf = glyf
        @loca = long ? loca.unpack("N#{count + 1}") : loca.unpack("n#{count + 1}").map { |v| v * 2 }
      end

      # Closed polygons as flat [x, y, x, y, ...] arrays in font units.
      def contours(gid, depth = 0)
        from = @loca[gid]
        upto = @loca[gid + 1]
        return [] if from.nil? || upto.nil? || upto <= from || depth > MAX_DEPTH

        count = @glyf.unpack1("s>", offset: from)
        count.negative? ? composite(from + 10, depth) : simple(from + 10, count)
      end

      private

      def simple(at, count)
        return [] if count.zero?

        ends = @glyf.unpack("n#{count}", offset: at)
        at += count * 2
        at += 2 + @glyf.unpack1("n", offset: at) # skip hinting instructions
        total = ends.last + 1
        flags = []
        while flags.size < total
          flag = @glyf.getbyte(at)
          at += 1
          flags << flag
          next if (flag & 8).zero?

          flags.concat([flag] * @glyf.getbyte(at))
          at += 1
        end
        xs, at = coordinates(flags, at, 2, 16)
        ys, = coordinates(flags, at, 4, 32)

        start = 0
        ends.map do |finish|
          range = start..finish
          start = finish + 1
          flatten(xs[range], ys[range], flags[range].map { |f| f.anybits?(1) })
        end
      end

      def coordinates(flags, at, short, same)
        value = 0
        list = flags.map do |flag|
          if flag.anybits?(short)
            delta = @glyf.getbyte(at)
            at += 1
            value += flag.anybits?(same) ? delta : -delta
          elsif flag.nobits?(same)
            value += @glyf.unpack1("s>", offset: at)
            at += 2
          end
          value
        end
        [list, at]
      end

      def flatten(xs, ys, on)
        size = xs.size
        return [] if size < 2

        # Start on the curve; between two control points the midpoint is on it.
        first = on.index(true)
        if first
          px = xs[first]
          py = ys[first]
        else
          first = 0
          px = (xs[-1] + xs[0]) / 2.0
          py = (ys[-1] + ys[0]) / 2.0
          first = -1
        end
        out = [px, py]
        start = [px, py]
        control = nil
        1.upto(size) do |step|
          i = (first + step) % size
          x = xs[i]
          y = ys[i]
          if on[i]
            control ? curve(out, px, py, *control, x, y) : out << x << y
            control = nil
            px = x
            py = y
          else
            if control
              mx = (control[0] + x) / 2.0
              my = (control[1] + y) / 2.0
              curve(out, px, py, *control, mx, my)
              px = mx
              py = my
            end
            control = [x, y]
          end
        end
        curve(out, px, py, *control, *start) if control
        out
      end

      def curve(out, x0, y0, x1, y1, x2, y2)
        1.upto(CURVE_STEPS) do |n|
          t = n.fdiv(CURVE_STEPS)
          u = 1 - t
          out << ((u * u * x0) + (2 * u * t * x1) + (t * t * x2)) <<
            ((u * u * y0) + (2 * u * t * y1) + (t * t * y2))
        end
      end

      def composite(at, depth)
        result = []
        loop do
          flags, gid = @glyf.unpack("nn", offset: at)
          at += 4
          if flags.anybits?(1)
            dx, dy = @glyf.unpack("s>s>", offset: at)
            at += 4
          else
            dx, dy = @glyf.unpack("cc", offset: at)
            at += 2
          end
          dx = dy = 0 if flags.nobits?(2) # point matching: rare, treat as no offset
          a = d = 1.0
          b = c = 0.0
          if flags.anybits?(8)
            a = d = @glyf.unpack1("s>", offset: at) / 16_384.0
            at += 2
          elsif flags.anybits?(0x40)
            a, d = @glyf.unpack("s>2", offset: at).map { |v| v / 16_384.0 }
            at += 4
          elsif flags.anybits?(0x80)
            a, b, c, d = @glyf.unpack("s>4", offset: at).map { |v| v / 16_384.0 }
            at += 8
          end
          contours(gid, depth + 1).each do |points|
            result << points.each_slice(2).flat_map { |x, y| [(a * x) + (c * y) + dx, (b * x) + (d * y) + dy] }
          end
          break if flags.nobits?(0x20)
        end
        result
      end
    end
  end
end
