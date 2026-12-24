# frozen_string_literal: true

module Termpresenter
  # What a slide is made of. Every block knows the step at which it appears.
  module Block
    Heading = Struct.new(:step, :level, :atoms)
    Paragraph = Struct.new(:step, :atoms)
    Item = Struct.new(:step, :depth, :marker, :atoms)
    Quote = Struct.new(:step, :atoms)
    Code = Struct.new(:step, :language, :lines)
    Table = Struct.new(:step, :rows, :aligns)
    Figure = Struct.new(:step, :path, :alt)
    Rule = Struct.new(:step)
    # Lists of blocks, side by side.
    Columns = Struct.new(:step, :columns)
    # Lines kept exactly as typed.
    Verbatim = Struct.new(:step, :lines)
  end

  # One page of a talk.
  class Slide
    attr_reader :blocks, :notes, :steps

    def initialize(blocks, notes: "", title: nil)
      @blocks = blocks
      @notes = notes
      @title = title
      @steps = all_blocks.map(&:step).max || 0
    end

    # The blocks, with those inside columns in place of the columns.
    def all_blocks
      blocks.flat_map { |block| block.is_a?(Block::Columns) ? block.columns.flatten(1) : [block] }
    end

    def title
      @title || heading || first_text || "(untitled)"
    end

    # Everything on the slide, for searching.
    def text
      @text ||= all_blocks.map { |block| block_text(block) }.join("\n")
    end

    # Headings and a few words: a title page, set in the middle.
    def centered?
      return true if blocks.any?(Block::Verbatim)
      return true if blocks.all?(Block::Figure)

      blocks.first.is_a?(Block::Heading) && blocks.size <= 4 &&
        blocks.all? { |b| b.is_a?(Block::Heading) || (b.is_a?(Block::Paragraph) && b.atoms.size <= 60) }
    end

    # The shell script on the slide, if there is one to run.
    def script
      code = all_blocks.find { |b| b.is_a?(Block::Code) && %w[sh bash shell zsh].include?(b.language.to_s.downcase) }
      code&.lines&.join("\n")
    end

    private

    def heading
      block = all_blocks.find { |b| b.is_a?(Block::Heading) }
      block && string(block.atoms)
    end

    def first_text
      text.lines.map(&:strip).find { |line| !line.empty? }
    end

    def string(atoms)
      atoms.map(&:char).join.tr("\n", " ")
    end

    def block_text(block)
      case block
      when Block::Code then block.lines.join("\n")
      when Block::Table then block.rows.map { |row| row.map { |cell| string(cell) }.join(" ") }.join("\n")
      when Block::Verbatim then block.lines.map { |line| string(line) }.join("\n")
      when Block::Figure then block.alt
      when Block::Rule then ""
      else string(block.atoms)
      end
    end
  end
end
