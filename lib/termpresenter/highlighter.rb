# frozen_string_literal: true

require "strscan"

module Termpresenter
  # Just enough syntax colouring to make code on a slide easier to scan.
  module Highlighter
    KEYWORDS = %w[
      abstract and as async await begin break case catch class const continue def default defer do done
      elif else elsif end ensure enum esac except export extends false fi final finally fn for foreach from
      func function go if impl implements import in include interface is lambda let loop match mod module mut
      new next nil none not null of or package pass private protected pub public raise redo require rescue
      retry return select self static struct super switch then this throw trait true try type undef unless
      until use using val var void when where while with yield None True False
    ].to_h { |word| [word, true] }.freeze
    SLASHES = %w[c h cc cpp c++ java js jsx ts tsx javascript typescript go rust rs swift kotlin php css scss cs dart].freeze
    PLAIN = ["", "text", "txt", "plain", "console", "output"].freeze

    module_function

    # One line of code to atoms.
    def atoms(line, language)
      language = language.to_s.downcase
      return Text.atoms(line, :code) if PLAIN.include?(language)

      comment = SLASHES.include?(language) ? %r{//.*|/\*.*?(?:\*/|\z)} : /#.*/
      comment = /--.*/ if %w[sql lua haskell hs].include?(language)
      scanner = StringScanner.new(line)
      result = []
      after_space = true
      until scanner.eos?
        style =
          if after_space && scanner.scan(comment) then :comment
          elsif scanner.scan(/"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`/) then :string
          elsif scanner.scan(/\d[\d_.xa-fA-F]*/) then :number
          elsif scanner.scan(/[[:alpha:]_][[:alnum:]_]*[?!]?/) then KEYWORDS[scanner.matched] ? :keyword : :code
          else
            scanner.getch
            :code
          end
        after_space = scanner.matched.match?(/[\s;,(){}]\z/)
        result.concat(Text.atoms(scanner.matched, style))
      end
      result
    end
  end
end
