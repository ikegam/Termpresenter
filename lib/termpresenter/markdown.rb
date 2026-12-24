# frozen_string_literal: true

require "date"
require "yaml"

module Termpresenter
  # Reads a Markdown file into slides, separated by lines of ---.
  class Markdown
    FENCE = /\A {0,3}(`{3,}|~{3,})\s*([^\s`{]*)/
    HEADING = /\A {0,3}(\#{1,6})\s+(.*?)(?:\s+#+)?\s*\z/
    ITEM = /\A(\s*)([-*+]|\d{1,9}[.)])\s+(.*)\z/
    FIGURE = /\A\s*!\[([^\]]*)\]\(\s*<?([^)>]+?)>?(?:\s+"[^"]*")?\s*\)\s*\z/
    TABLE_RULE = /\A\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*\z/
    PAUSE = /\A\s*(?:<!--\s*pause\s*-->|\. \. \.)\s*\z/

    COLUMN = /\A\s*<!--\s*column\s*-->\s*\z/
    COLUMNS_END = %r{\A\s*<!--\s*/columns?\s*-->\s*\z}

    attr_reader :meta, :slides

    def initialize(text, dir:, name: "markdown")
      @dir = dir
      @name = name
      @meta, body = front_matter(text)
      @slides = split(body).map { |lines| Page.new(lines, @dir, incremental: @meta["incremental"]).slide }
      @slides.reject! { |slide| slide.blocks.empty? && slide.notes.empty? }
    end

    private

    def front_matter(text)
      match = text.match(/\A---[ ]*\n(.*?)^(?:---|\.\.\.)[ ]*(?:\n|\z)/m)
      return [{}, text] unless match && match[1].match?(/\A(?:\s*#.*\n|\s*\n)*[\w-]+:(?:\s|$)/)

      meta = YAML.safe_load(match[1], permitted_classes: [Date, Time])
      raise Error, "#{@name}: front matter must be a mapping" unless meta.is_a?(Hash)

      [meta.transform_keys(&:to_s), match.post_match]
    rescue Psych::Exception => e
      raise Error, "#{@name}: bad front matter: #{e.message}"
    end

    # A separator inside a code fence or a comment is just text.
    def split(body)
      pages = [[]]
      fence = nil
      comment = false
      body.each_line(chomp: true) do |line|
        if fence
          fence = nil if line.match?(/\A {0,3}#{Regexp.escape(fence)}#{fence[0]}*\s*\z/)
        elsif comment
          comment = false if line.include?("-->")
        elsif (match = FENCE.match(line)) then fence = match[1]
        elsif line.include?("<!--") && !line.include?("-->") then comment = true
        elsif line.match?(/\A---+\s*\z/)
          pages << []
          next
        end
        pages.last << line
      end
      pages
    end

    # The parser for the lines of one slide.
    class Page
      def initialize(lines, dir, incremental: false)
        @lines = lines
        @dir = dir
        @incremental = incremental
        @blocks = []
        @notes = []
        @step = 0
        @open = nil # the paragraph, item or quote that the next line may continue
      end

      def slide
        parse(@lines.shift) until @lines.empty?
        close_columns
        Slide.new(@blocks, notes: @notes.join("\n\n"))
      end

      private

      def parse(line)
        case line
        when PAUSE
          @step += 1
          @open = nil
        when COLUMN then column
        when COLUMNS_END then close_columns
        when /\A\s*\z/ then @open = nil
        when /\A\s*<!--/ then comment(line)
        when FENCE then fence(Regexp.last_match(1), Regexp.last_match(2))
        when HEADING then add(Block::Heading.new(@step, Regexp.last_match(1).size, Inline.parse(Regexp.last_match(2))))
        when /\A\s*([*_])\s*(?:\1\s*){2,}\z/ then add(Block::Rule.new(@step))
        when FIGURE then figure(Regexp.last_match(2), Regexp.last_match(1))
        when ITEM then item(*Regexp.last_match.captures)
        when /\A\s*>\s?(.*)\z/ then quote(Regexp.last_match(1))
        else
          line.include?("|") && @lines.first&.include?("|") && @lines.first.match?(TABLE_RULE) ? table(line) : text(line)
        end
      end

      def add(block)
        @open = nil
        @blocks << block
      end

      # Everything up to the end of the columns goes into the newest one.
      def column
        @open = nil
        unless @columns
          @above = @blocks
          @columns = []
        end
        @columns << (@blocks = [])
      end

      def close_columns
        return unless @columns

        @open = nil
        columns = @columns.reject(&:empty?)
        @blocks = @above
        @blocks << Block::Columns.new(0, columns) unless columns.empty?
        @columns = nil
      end

      def comment(line)
        text = +line.sub(/\A\s*<!--/, "")
        text << "\n" << @lines.shift until text.include?("-->") || @lines.empty?
        note, rest = text.split("-->", 2)
        @notes << note.strip.sub(/\Anotes?:\s*/i, "") unless note.strip.empty?
        @lines.unshift(rest) unless rest.to_s.strip.empty?
      end

      def fence(mark, language)
        code = []
        until @lines.empty?
          line = @lines.shift
          break if line.match?(/\A {0,3}#{Regexp.escape(mark)}#{mark[0]}*\s*\z/)

          code << line
        end
        add(Block::Code.new(@step, language, code))
      end

      def figure(path, alt)
        add(Block::Figure.new(@step, File.expand_path(path, @dir), alt))
      end

      def item(indent, marker, content)
        @step += 1 if @incremental
        # Deeper than the item above by any amount is one level down.
        @indents = [] unless @blocks.last.is_a?(Block::Item)
        @indents.pop while @indents.any? && @indents.last > indent.size
        @indents << indent.size unless @indents.last == indent.size
        ordered = marker.match?(/\d/)
        checkbox = content.slice!(/\A\[[ xX]\]\s+/)
        marker = (checkbox.match?(/x/i) ? "✓" : "□") if checkbox
        block = Block::Item.new(@step, @indents.size - 1, ordered || checkbox ? marker : nil, Inline.parse(content))
        add(block)
        @open = block
        @source = content
      end

      def quote(content)
        if @open.is_a?(Block::Quote)
          extend_open(content)
        else
          add(@open = Block::Quote.new(@step, Inline.parse(content, :quote)))
          @open = @blocks.last
          @source = content
        end
      end

      def text(line)
        content = line.strip
        content += "\n" if line.match?(/(?:  |\\)\z/)
        content = content.sub(/\\\n\z/, "\n")
        return extend_open(content) if @open

        add(Block::Paragraph.new(@step, Inline.parse(content)))
        @open = @blocks.last
        @source = content
        strip_break
      end

      # Emphasis may span lines, so the whole text is parsed again.
      def extend_open(content)
        @source = join(@source, content)
        @open.atoms = Inline.parse(@source, @open.is_a?(Block::Quote) ? :quote : :text)
        strip_break
      end

      def strip_break
        @open.atoms.pop while @open.atoms.last&.char == "\n"
      end

      # Japanese has no spaces between words, so none appears at a line break.
      def join(left, right)
        return left + right if left.end_with?("\n") || left.empty? || right.empty?

        wide = Text.width(left[-1]) == 2 && Text.width(right[0]) == 2
        "#{left}#{" " unless wide}#{right}"
      end

      def table(line)
        aligns = cells(@lines.shift).map do |cell|
          case cell
          when /\A:.*:\z/ then :center
          when /:\z/ then :right
          else :left
          end
        end
        rows = [cells(line)]
        rows << cells(@lines.shift) while @lines.first&.include?("|")
        rows = rows.map { |row| Array.new(aligns.size) { |i| Inline.parse(row[i].to_s) } }
        add(Block::Table.new(@step, rows, aligns))
      end

      def cells(line)
        line.strip.delete_prefix("|").sub(/(?<!\\)\|\z/, "").split(/(?<!\\)\|/, -1).map { |cell| cell.strip.gsub("\\|", "|") }
      end
    end
  end
end
