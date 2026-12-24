# frozen_string_literal: true

module Termpresenter
  module Font
    # Outlines from the "CFF " table of OpenType fonts (Noto CJK, Source Han...).
    class Cff
      # A CFF INDEX: a counted array of byte strings, read on demand.
      class Index
        attr_reader :count, :finish

        def initialize(data, start)
          @data = data
          @count = data.unpack1("n", offset: start)
          if @count.zero?
            @finish = start + 2
            return
          end
          @size = data.getbyte(start + 2)
          @offsets = start + 3
          @base = @offsets + ((@count + 1) * @size) - 1
          @finish = @base + offset(@count)
        end

        def [](index)
          return if index.negative? || index >= @count

          from = offset(index)
          @data.byteslice(@base + from, offset(index + 1) - from)
        end

        private

        def offset(index)
          at = @offsets + (index * @size)
          @size.times.reduce(0) { |value, i| (value << 8) | @data.getbyte(at + i) }
        end
      end

      CURVE_STEPS = 8

      def initialize(data)
        @data = data
        names = Index.new(data, data.getbyte(2))
        tops = Index.new(data, names.finish)
        strings = Index.new(data, tops.finish)
        @global = Index.new(data, strings.finish)
        top = dict(tops[0])
        @chars = Index.new(data, top.fetch(17).first)
        if top.key?(1230)
          fonts = Index.new(data, top.fetch(1236).first)
          @locals = Array.new(fonts.count) { |i| local_subrs(dict(fonts[i])) }
          @select = top.fetch(1237).first
        else
          @locals = [local_subrs(top)]
        end
      end

      # Closed polygons as flat [x, y, x, y, ...] arrays in font units.
      def contours(gid)
        code = @chars[gid] or return []
        Charstring.new(@global, @locals[font_of(gid)]).run(code)
      end

      private

      def local_subrs(top)
        size, start = top[18]
        return unless start

        offset = dict(@data.byteslice(start, size))[19]
        offset && Index.new(@data, start + offset.first)
      end

      def font_of(gid)
        return 0 unless @select

        case @data.getbyte(@select)
        when 0 then @data.getbyte(@select + 1 + gid)
        when 3 then range_of(gid)
        else raise Error, "unsupported FDSelect format"
        end
      end

      def range_of(gid)
        count = @data.unpack1("n", offset: @select + 1)
        after = (0...count).bsearch { |i| @data.unpack1("n", offset: @select + 3 + (i * 3)) > gid } || count
        @data.getbyte(@select + 3 + ((after - 1) * 3) + 2)
      end

      # Operators 12 x are stored under 1200 + x.
      def dict(bytes)
        result = {}
        operands = []
        i = 0
        while i < bytes.bytesize
          b = bytes.getbyte(i)
          i += 1
          case b
          when 12
            result[1200 + bytes.getbyte(i)] = operands
            operands = []
            i += 1
          when 0..21
            result[b] = operands
            operands = []
          when 28
            operands << bytes.unpack1("s>", offset: i)
            i += 2
          when 29
            operands << bytes.unpack1("l>", offset: i)
            i += 4
          when 30
            i += 1 until (bytes.getbyte(i) & 0xF) == 0xF
            i += 1
            operands << 0.0 # reals never matter for outlines
          when 32..246 then operands << (b - 139)
          when 247..250
            operands << (((b - 247) * 256) + bytes.getbyte(i) + 108)
            i += 1
          when 251..254
            operands << ((-(b - 251) * 256) - bytes.getbyte(i) - 108)
            i += 1
          end
        end
        result
      end

      # Interpreter for one Type 2 charstring.
      class Charstring
        MAX_DEPTH = 10

        def initialize(global, local)
          @global = global
          @local = local
          @stack = []
          @contours = []
          @points = nil
          @x = @y = 0
          @hints = 0
        end

        def run(code)
          execute(code, 0)
          @contours.select { |points| points.size >= 6 }
        end

        private

        def execute(code, depth)
          raise Error, "charstring nested too deeply" if depth > MAX_DEPTH

          i = 0
          size = code.bytesize
          while i < size
            b = code.getbyte(i)
            i += 1
            if b >= 32
              if b <= 246 then @stack << (b - 139)
              elsif b <= 250
                @stack << (((b - 247) * 256) + code.getbyte(i) + 108)
                i += 1
              elsif b <= 254
                @stack << ((-(b - 251) * 256) - code.getbyte(i) - 108)
                i += 1
              else
                @stack << (code.unpack1("l>", offset: i) / 65_536.0)
                i += 4
              end
              next
            end

            case b
            when 28
              @stack << code.unpack1("s>", offset: i)
              i += 2
            when 1, 3, 18, 23 then count_hints
            when 19, 20
              count_hints
              i += (@hints + 7) / 8
            when 10 then return true if call(@local, depth)
            when 29 then return true if call(@global, depth)
            when 11 then return false
            when 14 then return true
            when 12
              flex(code.getbyte(i))
              i += 1
            else draw(b)
            end
          end
          false
        end

        def count_hints
          @hints += @stack.size / 2
          @stack.clear
        end

        def call(subrs, depth)
          return false unless subrs

          bias = if subrs.count < 1240 then 107
                 elsif subrs.count < 33_900 then 1131
                 else 32_768
                 end
          code = subrs[@stack.pop.to_i + bias]
          code ? execute(code, depth + 1) : false
        end

        def draw(operator)
          s = @stack
          case operator
          when 21 then move(s[-2], s[-1])
          when 22 then move(s[-1], 0)
          when 4 then move(0, s[-1])
          when 5 then s.each_slice(2) { |dx, dy| line(dx, dy) }
          when 6, 7
            s.each_with_index { |d, n| (operator == 6) == n.even? ? line(d, 0) : line(0, d) }
          when 8 then s.each_slice(6) { |c| curve(*c) }
          when 24
            s[0...-2].each_slice(6) { |c| curve(*c) }
            line(s[-2], s[-1])
          when 25
            s[0...-6].each_slice(2) { |dx, dy| line(dx, dy) }
            curve(*s[-6..])
          when 26
            first = s.size.odd? ? s.shift : 0
            s.each_slice(4) do |a, b, c, d|
              curve(first, a, b, c, 0, d)
              first = 0
            end
          when 27
            first = s.size.odd? ? s.shift : 0
            s.each_slice(4) do |a, b, c, d|
              curve(a, first, b, c, d, 0)
              first = 0
            end
          when 30, 31 then alternate(operator == 31)
          end
          s.clear
        end

        def alternate(horizontal)
          last = @stack.size % 4 == 1 ? @stack.pop : 0
          groups = @stack.each_slice(4).to_a
          groups.each_with_index do |(a, b, c, d), n|
            extra = n == groups.size - 1 ? last : 0
            horizontal ? curve(a, 0, b, c, extra, d) : curve(0, a, b, c, d, extra)
            horizontal = !horizontal
          end
        end

        def flex(operator)
          s = @stack
          case operator
          when 34
            curve(s[0], 0, s[1], s[2], s[3], 0)
            curve(s[4], 0, s[5], -s[2], s[6], 0)
          when 35
            curve(*s[0, 6])
            curve(*s[6, 6])
          when 36
            curve(s[0], s[1], s[2], s[3], s[4], 0)
            curve(s[5], 0, s[6], s[7], s[8], -(s[1] + s[3] + s[7]))
          when 37
            dx = s[0] + s[2] + s[4] + s[6] + s[8]
            dy = s[1] + s[3] + s[5] + s[7] + s[9]
            curve(*s[0, 6])
            dx.abs > dy.abs ? curve(*s[6, 4], s[10], -dy) : curve(*s[6, 4], -dx, s[10])
          end
          s.clear
        end

        def move(dx, dy)
          @x += dx
          @y += dy
          @contours << (@points = [@x, @y])
        end

        def line(dx, dy)
          move(0, 0) unless @points
          @points << (@x += dx) << (@y += dy)
        end

        def curve(dx1, dy1, dx2, dy2, dx3, dy3)
          move(0, 0) unless @points
          x0 = @x
          y0 = @y
          x1 = x0 + dx1
          y1 = y0 + dy1
          x2 = x1 + dx2
          y2 = y1 + dy2
          @x = x2 + dx3
          @y = y2 + dy3
          1.upto(CURVE_STEPS) do |n|
            t = n.fdiv(CURVE_STEPS)
            u = 1 - t
            a = u * u * u
            b = 3 * u * u * t
            c = 3 * u * t * t
            d = t * t * t
            @points << ((a * x0) + (b * x1) + (c * x2) + (d * @x)) <<
              ((a * y0) + (b * y1) + (c * y2) + (d * @y))
          end
        end
      end
    end
  end
end
