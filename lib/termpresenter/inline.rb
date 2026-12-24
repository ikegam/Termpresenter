# frozen_string_literal: true

require "strscan"

module Termpresenter
  # Markdown inside a line: emphasis, code, links.
  module Inline
    ENTITIES = { "&amp;" => "&", "&lt;" => "<", "&gt;" => ">", "&quot;" => '"', "&nbsp;" => "\u00A0" }.freeze

    module_function

    def parse(text, style = :text)
      scanner = StringScanner.new(text)
      out = []
      until scanner.eos?
        if scanner.scan(/\\([!-\/:-@\[-`{-~])/) then out.concat(Text.atoms(scanner[1], style))
        elsif scanner.scan(/(`+)(.+?)(?<!`)\1(?!`)/) then out.concat(Text.atoms(scanner[2].strip, :code))
        elsif scanner.scan(/\*\*(?=\S)(.+?\*?)\*\*/) then out.concat(parse(scanner[1], :strong))
        elsif scanner.scan(/~~(?=\S)(.+?)~~/) then out.concat(parse(scanner[1], :strike))
        elsif scanner.scan(/\*(?=[^\s*])(.+?)\*/) then out.concat(parse(scanner[1], emphasis(style)))
        elsif word_start?(out) && scanner.scan(/__(?=\S)(.+?)__(?![[:alnum:]])/) then out.concat(parse(scanner[1], :strong))
        elsif word_start?(out) && scanner.scan(/_(?=[^\s_])(.+?)_(?![[:alnum:]])/) then out.concat(parse(scanner[1], emphasis(style)))
        elsif scanner.scan(/!\[([^\]]*)\]\([^)]*\)/) then out.concat(Text.atoms(scanner[1], :em))
        elsif scanner.scan(/\[((?:\\.|[^\]\\])+)\]\([^)]*\)/) then out.concat(parse(scanner[1], :link))
        elsif scanner.scan(%r{<(https?://[^>\s]+)>}) then out.concat(Text.atoms(scanner[1], :link))
        elsif scanner.scan(%r{<br\s*/?>}i) then out << Text::Atom.new("\n", style)
        elsif scanner.scan(/&(?:amp|lt|gt|quot|nbsp);/) then out.concat(Text.atoms(ENTITIES[scanner.matched], style))
        elsif scanner.scan(/[^\\`*~_!\[<&\n]+/) then out.concat(Text.atoms(scanner.matched, style))
        else out << Text::Atom.new(scanner.getch, style)
        end
      end
      out
    end

    def emphasis(style)
      style == :text ? :em : style
    end

    # snake_case is not emphasis.
    def word_start?(out)
      out.empty? || !out.last.char.match?(/[[:alnum:]]/)
    end

    private_class_method :emphasis, :word_start?
  end
end
