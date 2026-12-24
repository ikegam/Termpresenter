# frozen_string_literal: true

module Termpresenter
  # Arranges a slide on a screen of cols x rows. Text is set as large as fits;
  # where big letters would be illegible it falls back to ordinary characters.
  #
  # A line is an array of [string, style] segments.
  class Layout
    MARGIN = 2
    COLUMN_GAP = 4
    SHRINK = 0.94
    # Text size in rows per em; nil means ordinary characters. A roomy size puts
    # blank lines between the items of a list.
    Size = Struct.new(:heading, :body, :roomy)
    # A block with its height known, drawn only once a size is settled on.
    Box = Struct.new(:block, :rows, :gap, :cut, :draw)

    FRAMES = { true => %w[╭ ─ ╮ │ ╰ ╯], false => %w[+ - + | + +] }.freeze

    def initialize(fonts:, caps:)
      @caps = caps
      @fonts = fonts
      @big = BigText.new(fonts, caps)
      @grid = BigText.new(fonts.mono, caps, grid: true)
      @pictures = {}
    end

    # All lines of the slide; more than rows when it does not fit. Blocks of a
    # later step leave their space blank so that nothing moves when they appear.
    def render(slide, cols, rows, step: slide.steps)
      slide = in_words(slide) if @caps.images == :text
      width = [cols - (MARGIN * 2), 1].max
      centered = slide.centered?
      boxes = arrange(slide, width, rows, centered)
      total = height(boxes)
      lines = Array.new(centered ? [(rows - total) / 2, 0].max : [rows - total, 1].min.clamp(0, 1)) { [] }
      # Under a heading, the rest sits a little above the middle of what is left.
      spare = centered || !slide.blocks.first.is_a?(Block::Heading) ? 0 : [(rows - total - 1) / 3, 0].max
      boxes.first.gap = 0
      boxes[1].gap += spare if boxes.size > 1
      lines.concat(stack(boxes, width, centered, step)).map { |line| indent(line, MARGIN) }
    end

    private

    # Without pictures, their comments have to do.
    def in_words(slide)
      return slide if slide.all_blocks.none?(Block::Figure)

      Slide.new(comments_for(slide.blocks))
    end

    def comments_for(blocks)
      blocks.map do |block|
        case block
        when Block::Columns then Block::Columns.new(block.step, block.columns.map { |column| comments_for(column) })
        when Block::Figure
          comment = block.alt.empty? ? File.basename(block.path) : block.alt
          Block::Paragraph.new(block.step, Text.atoms("[#{Text.clean(comment)}]", :em))
        else block
        end
      end
    end

    # The lines of boxes, one below the other.
    def stack(boxes, width, centered, step)
      boxes.each_with_index.flat_map do |box, i|
        blank = Array.new(i.zero? ? 0 : box.gap) { [] }
        next blank + side_by_side(box, step) if box.block.is_a?(Block::Columns)

        blank + (box.block.step > step ? Array.new(box.rows) { [] } : drawn(box, width, centered))
      end
    end

    def side_by_side(box, step)
      width, columns = box.draw
      columns = columns.map { |boxes| stack(boxes, width, false, step) }
      Array.new(box.rows) do |y|
        columns.each_with_index.reduce([]) do |line, (column, i)|
          column[y].nil? || column[y].empty? ? line : beside(line, i * (width + COLUMN_GAP), column[y])
        end
      end
    end

    def arrange(slide, width, rows, centered)
      boxes = nil
      sizes(slide, rows, centered).each do |size|
        boxes = measure(slide, size, width, rows, centered)
        return boxes if boxes.none?(&:cut) && height(boxes) <= rows
      end
      boxes
    end

    def height(boxes)
      boxes.sum(&:rows) + boxes.drop(1).sum(&:gap)
    end

    def drawn(box, width, centered)
      lines = box.draw.call.first(box.rows)
      lines += Array.new(box.rows - lines.size) { [] }
      return lines unless centered || box.block.is_a?(Block::Figure)

      widest = lines.map { |line| columns(line) }.max || 0
      lines.map { |line| indent(line, [(width - widest) / 2, 0].max) }
    end

    # Candidate sizes, best first.
    def sizes(slide, rows, centered)
      blocks = slide.all_blocks
      grid, prose = blocks.partition { |block| block.is_a?(Block::Code) || block.is_a?(Block::Table) }
                          .map { |list| list.flat_map { |block| text_atoms(block) } }
      atoms = grid + prose
      plain = Size.new(nil, nil)
      return [plain] if atoms.empty? || !@fonts.available?

      top = centered ? rows / 2.0 : rows / 4.5
      least = [@big.smallest(prose), @grid.smallest(grid)].max
      bodies = shrink(top, least).map { |em| Size.new([em * 1.3, rows / 2.0].min, em) }
      return bodies.empty? ? [Size.new(least, least)] : bodies unless @caps.printable?(atoms.map(&:char).join)

      plains = [Size.new(nil, nil, true), plain]
      return bodies + plains unless blocks.any?(Block::Heading)

      headings = blocks.grep(Block::Heading).flat_map(&:atoms)
      titles = shrink([rows * 0.3, 12].min, @big.smallest(headings))
      bodies + [true, false].flat_map { |roomy| titles.map { |em| Size.new(em, nil, roomy) } } + plains
    end

    def shrink(from, to)
      list = []
      while from >= to
        list << from
        from *= SHRINK
      end
      list << to if list.any? && list.last > to
      list
    end

    def text_atoms(block)
      case block
      when Block::Verbatim then block.lines.flatten(1)
      when Block::Code then block.lines.flat_map { |line| Text.atoms(line) }
      when Block::Table then block.rows.flatten(2)
      when Block::Figure, Block::Rule then []
      else block.atoms
      end
    end

    def measure(slide, size, width, rows, centered)
      top_level = slide.all_blocks.grep(Block::Heading).map(&:level).min
      pile(slide.blocks, size, width, rows, centered, top_level)
    end

    def pile(blocks, size, width, rows, centered, top_level)
      previous = nil
      boxes = blocks.map do |block|
        box = box(block, size, width, centered, top_level)
        box.gap = gap(previous, block, size)
        previous = block
        box
      end
      boxes.each { |box| place_columns(box, size, width, rows - height(boxes), top_level) if box.block.is_a?(Block::Columns) }
      place_figures(boxes, width, rows)
    end

    def place_columns(box, size, width, rows, top_level)
      count = box.block.columns.size
      each = [(width - (COLUMN_GAP * (count - 1))) / count, 1].max
      columns = box.block.columns.map { |blocks| pile(blocks, size, each, [rows, 1].max, false, top_level) }
      box.rows = columns.map { |boxes| height(boxes) }.max
      box.cut = columns.flatten(1).any?(&:cut)
      box.draw = [each, columns]
    end

    def gap(previous, block, size)
      em = size.body
      return em ? (em * 0.15).ceil : (size.roomy ? 1 : 0) if previous.is_a?(Block::Item) && block.is_a?(Block::Item)

      em ? (em * 0.35).ceil : 1
    end

    def box(block, size, width, centered, top_level)
      case block
      when Block::Heading then heading(block, size, width, centered, top_level)
      when Block::Paragraph then text(block, block.atoms, size.body, width, centered)
      when Block::Item then item(block, size.body, width)
      when Block::Quote then quote(block, size.body, width)
      when Block::Verbatim then verbatim(block, size.body, width)
      when Block::Code then size.body ? big_code(block, size.body, width) : code(block, width)
      when Block::Table then table(block, size.body, width)
      when Block::Rule then Box.new(block, 1, 0, false, -> { [[[line_char * width, :border]]] })
      when Block::Figure, Block::Columns then Box.new(block, 0, 0, false, nil)
      end
    end

    def heading(block, size, width, centered, top_level)
      em = size.heading
      em *= [1.0, 0.85][block.level - top_level] || 0.75 if em
      em = [em, size.body || 0, @big.smallest(block.atoms)].max if em
      atoms = block.atoms.map { |atom| Text::Atom.new(atom.char, atom.style == :text ? :heading : atom.style) }
      box = text(block, atoms, em, width, centered)
      box.cut ||= em && box.rows > @big.rows(centered ? 3 : 2, em)
      box
    end

    def text(block, atoms, em, width, centered = false)
      lines, cut = wrap(atoms, em, width)
      Box.new(block, line_rows(lines.size, em), 0, cut, -> { draw_text(center(lines, em, centered), em) })
    end

    def wrap(atoms, em, width)
      return Text.wrap(atoms, width) unless em

      lines, cut = Text.wrap(atoms, width) { |atom| @big.width(atom, em) }
      return [lines, cut] if lines.size < 2

      # Smaller type reads better than very short lines, or a last line with only
      # a letter or two on it.
      last = lines.last.sum { |atom| @big.width(atom, em) }
      [lines, cut || width < em * 2 * 9 || last < width * 0.2]
    end

    def line_rows(count, em)
      em ? @big.rows(count, em) : count
    end

    def draw_text(lines, em)
      em ? @big.render(lines, em) : lines.map { |line| Text.segments(line) }
    end

    # Pads the shorter lines with blanks on the left.
    def center(lines, em, centered)
      return lines if !centered || lines.size < 2

      space = Text::Atom.new(" ", :text)
      unit = em ? @big.width(space, em) : 1
      widths = lines.map { |line| line.sum { |atom| em ? @big.width(atom, em) : Text.char_width(atom.char) } }
      lines.zip(widths).map { |line, used| Array.new(((widths.max - used) / 2 / unit).round) { space } + line }
    end

    def item(block, em, width)
      marker = Text.atoms(block.marker || (block.depth.even? ? bullet(em) : "-"), :bullet)
      slot = em ? (marker.sum { |atom| @big.width(atom, em) } + (em * 0.6)).ceil : marker.size + 1
      before = (block.depth * (em ? em * 2 : 2)).round
      room = [width - before - slot, 1].max
      lines, cut = wrap(block.atoms, em, room)
      Box.new(block, line_rows(lines.size, em), 0, cut, lambda {
        left = draw_text([marker], em)
        draw_text(lines, em).each_with_index.map do |line, i|
          indent(beside(left[i] || [], slot, line), before)
        end
      })
    end

    def bullet(em)
      em || @caps.utf8? ? "•" : "*"
    end

    def quote(block, em, width)
      box = text(block, block.atoms, em, [width - 3, 1].max)
      inner = box.draw
      bar = [[frame[3], :border]]
      box.draw = -> { inner.call.map { |line| beside(bar, 3, line) } }
      box
    end

    def verbatim(block, em, width)
      if em
        cut = block.lines.any? { |line| line.sum { |atom| @big.width(atom, em) } > width }
        Box.new(block, @big.rows(block.lines.size, em), 0, cut, -> { @big.render(block.lines, em) })
      else
        lines = block.lines.flat_map { |line| Text.wrap(line, width).first }
        Box.new(block, lines.size, 0, false, -> { lines.map { |line| Text.segments(line) } })
      end
    end

    def big_code(block, em, width)
      grid(block, block.lines.map { |line| Highlighter.atoms(line, block.language) }, em, width)
    end

    # Lines that must not be broken, in fixed columns. If nothing smaller will
    # do, what is too long goes off the edge.
    def grid(block, lines, em, width)
      kept = lines.map do |line|
        used = 1
        line.take_while { |atom| (used += @grid.width(atom, em)) <= width }
      end
      cut = kept != lines
      lines = kept
      Box.new(block, @grid.rows(lines.size, em), 0, cut, -> { @grid.render(lines, em) })
    end

    def code(block, width)
      room = [width - 4, 1].max
      Box.new(block, block.lines.size + 2, 0, false, lambda {
        lines = block.lines.map { |line| Text.truncate(line, room, ellipsis: ellipsis) }
        inner = [lines.map { |line| Text.width(line) }.max || 0, Text.width(block.language.to_s) + 2].max
        inner = [inner, room].min
        left, bar, right, side, bottom, corner = frame
        label = block.language.to_s.empty? ? "" : Text.truncate(" #{block.language} ", inner, ellipsis: "")
        top = "#{left}#{bar}#{label}#{bar * [inner + 1 - Text.width(label), 0].max}#{right}"
        body = lines.map do |line|
          atoms = Highlighter.atoms(line, block.language)
          [["#{side} ", :border], *Text.segments(atoms), ["#{" " * (inner - Text.width(line))} #{side}", :border]]
        end
        [[[top, :border]], *body, [["#{bottom}#{bar * (inner + 2)}#{corner}", :border]]]
      })
    end

    def table(block, em, width)
      widths = block.rows.transpose.map { |cells| cells.map { |cell| cell.sum { |atom| Text.char_width(atom.char) } }.max }
      return grid(block, table_lines(block, widths), em, width) if em

      room = width - (3 * (widths.size - 1))
      widths[widths.index(widths.max)] -= 1 while widths.sum > room && widths.max > 1
      Box.new(block, block.rows.size + 1, 0, false, -> { table_lines(block, widths).map { |line| Text.segments(line) } })
    end

    # Lines of atoms, with a rule under the header.
    def table_lines(block, widths)
      bar = Text.atoms(" #{frame[3]} ", :border)
      rows = block.rows.each_with_index.map do |row, i|
        cells = row.each_with_index.map { |cell, n| cell(cell, widths[n], block.aligns[n], i.zero?) }
        cells.flat_map { |cell| bar + cell }.drop(bar.size)
      end
      cross = @caps.utf8? ? "─┼─" : "-+-"
      rows.insert(1, Text.atoms(widths.map { |w| line_char * w }.join(cross), :border))
    end

    def cell(atoms, width, align, header)
      atoms = atoms.map { |atom| Text::Atom.new(atom.char, :heading) } if header
      used = 0
      atoms = atoms.take_while { |atom| (used += Text.char_width(atom.char)) <= width }
      free = width - atoms.sum { |atom| Text.char_width(atom.char) }
      left = { left: 0, right: free, center: free / 2 }[align]
      Text.atoms(" " * left) + atoms + Text.atoms(" " * (free - left))
    end

    # Pictures share the rows that the text leaves over.
    def place_figures(boxes, width, rows)
      figures = boxes.select { |box| box.block.is_a?(Block::Figure) }
      return boxes if figures.empty?

      share = (rows - height(boxes)) / figures.size
      wanted = rows * 0.45 / figures.size
      figures.each do |box|
        cramped = share < wanted
        place_figure(box, width, [share, wanted.ceil, 1].max)
        box.cut = cramped
      end
      boxes
    end

    def place_figure(box, width, rows)
      picture = picture(box.block.path)
      cols, used = picture.fit(width, rows)
      box.rows = used
      box.draw = lambda {
        next picture.render(cols, used) unless picture.real?

        blank = " " * cols
        [[[blank, Placement.new(picture, cols, used, box.block.alt)]], *Array.new(used - 1) { [[blank, :text]] }]
      }
    rescue Error => e
      box.rows = 1
      message = [box.block.alt, e.message].reject { |part| part.to_s.empty? }.join(": ")
      box.draw = -> { [[["[#{Text.truncate(Text.clean(message), [width - 2, 1].max, ellipsis: ellipsis)}]", :error]]] }
    end

    def picture(path)
      stamp = File.exist?(path) ? File.mtime(path) : nil
      cached, picture = @pictures[path]
      return picture if picture && cached == stamp

      @pictures.shift if @pictures.size > 20
      picture = Picture.new(Image.load(path), @caps)
      @pictures[path] = [stamp, picture]
      picture
    end

    def frame
      FRAMES[@caps.utf8?]
    end

    def line_char
      frame[1]
    end

    def ellipsis
      @caps.utf8? ? "…" : "~"
    end

    def columns(line)
      line.sum { |string, _| Text.width(string) }
    end

    def indent(line, cols)
      cols.zero? || line.empty? ? line : [[" " * cols, :text], *line]
    end

    def beside(left, slot, right)
      [*left, [" " * [slot - columns(left), 0].max, :text], *right]
    end
  end
end
