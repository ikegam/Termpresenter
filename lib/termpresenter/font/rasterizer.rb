# frozen_string_literal: true

module Termpresenter
  module Font
    # A glyph as pixel coverage (0.0 to 1.0). left/top place it relative to the
    # pen position on the baseline, y growing downwards.
    GlyphBitmap = Struct.new(:left, :top, :width, :height, :coverage)

    # Exact-area scan conversion: every edge adds its signed area to the pixels
    # it crosses, and a running sum along each row turns that into coverage.
    module Rasterizer
      EMPTY = GlyphBitmap.new(0, 0, 0, 0, [].freeze).freeze

      module_function

      def render(contours, scale_x, scale_y)
        return EMPTY if contours.empty?

        shapes = contours.map { |points| scale(points, scale_x, -scale_y) }
        xs = shapes.flat_map { |s| s.each_slice(2).map(&:first) }.minmax
        ys = shapes.flat_map { |s| s.each_slice(2).map(&:last) }.minmax
        left = xs[0].floor
        top = ys[0].floor
        width = xs[1].ceil - left + 2
        height = ys[1].ceil - top
        return EMPTY if height <= 0

        cells = Array.new(width * height, 0.0)
        shapes.each { |points| trace(points, cells, width, height, left, top) }
        GlyphBitmap.new(left, top, width, height, accumulate(cells, width, height))
      end

      def scale(points, scale_x, scale_y)
        points.each_with_index.map { |v, i| v * (i.even? ? scale_x : scale_y) }
      end

      def trace(points, cells, width, height, left, top)
        x0 = points[-2] - left
        y0 = points[-1] - top
        i = 0
        while i < points.size
          x1 = points[i] - left
          y1 = points[i + 1] - top
          if y0 < y1 then edge(cells, width, height, x0, y0, x1, y1, 1.0)
          elsif y1 < y0 then edge(cells, width, height, x1, y1, x0, y0, -1.0)
          end
          x0 = x1
          y0 = y1
          i += 2
        end
      end

      def edge(cells, width, height, x0, y0, x1, y1, sign)
        slope = (x1 - x0) / (y1 - y0)
        x = x0
        y = y0.floor
        last = [y1.ceil, height].min
        while y < last
          from = y0 > y ? y0 : y
          upto = y1 < y + 1 ? y1 : y + 1
          dy = upto - from
          following = x + (slope * dy)
          area = dy * sign
          a, b = x < following ? [x, following] : [following, x]
          first = a.floor
          final = b.ceil
          at = (y * width) + first
          if final <= first + 1
            middle = ((a + b) * 0.5) - first
            cells[at] += area * (1 - middle)
            cells[at + 1] += area * middle
          else
            per = 1.0 / (b - a)
            head = 0.5 * per * ((1 - (a - first))**2)
            tail = 0.5 * per * ((b - final + 1)**2)
            span = final - first
            cells[at] += area * head
            if span == 2
              cells[at + 1] += area * (1 - head - tail)
            else
              second = per * (1.5 - (a - first))
              cells[at + 1] += area * (second - head)
              n = 2
              while n < span - 1
                cells[at + n] += area * per
                n += 1
              end
              cells[at + span - 1] += area * (1 - second - ((span - 3) * per) - tail)
            end
            cells[at + span] += area * tail
          end
          x = following
          y += 1
        end
      end

      def accumulate(cells, width, height)
        i = 0
        height.times do
          sum = 0.0
          width.times do
            sum += cells[i]
            value = sum.abs
            cells[i] = value > 1.0 ? 1.0 : value
            i += 1
          end
        end
        cells
      end

      private_class_method :scale, :trace, :edge, :accumulate
    end
  end
end
