# frozen_string_literal: true

require "open3"

module Termpresenter
  module Font
    # Finds font files, through fontconfig when it is there.
    module Finder
      DIRECTORIES = [
        "~/.fonts", "~/.local/share/fonts", "/usr/share/fonts", "/usr/local/share/fonts",
        "~/Library/Fonts", "/Library/Fonts", "/System/Library/Fonts"
      ].freeze
      # Used only without fontconfig: most wanted first.
      KNOWN = [
        /NotoSansCJK(?:jp)?-(?<w>Regular|Bold)/i, /NotoSansJP/i, /SourceHanSans.*-(?<w>Regular|Bold)/i,
        /ヒラギノ角ゴシック W[36]/, /ipaexg|ipagp|ipag/i, /TakaoP?Gothic/i, /VL-?P?Gothic/i,
        /DejaVuSans(?<w>-Bold)?\./, /LiberationSans-(?<w>Regular|Bold)/
      ].freeze

      module_function

      # Loads what --font names: a file ("x.ttc" or "x.ttc:2") or a family.
      def load(name, bold: false)
        file, index = name.match(/\A(.*?)(?::(\d+))?\z/m).captures
        return Sfnt.new(File.expand_path(file), index.to_i) if File.file?(File.expand_path(file))

        found = match("#{name}#{":bold" if bold}")
        found or raise Error, "font not found: #{name}"
      end

      def default(bold: false, mono: false)
        match("#{mono ? "monospace" : "sans-serif"}:lang=ja#{":bold" if bold}") || scan(bold)
      end

      # Some font that has the character, for text the main font cannot draw.
      def covering(codepoint)
        candidates = fontconfig("fc-list", "-f", "%{file}\t%{index}\n", ":charset=#{codepoint.to_s(16)}")
        candidates.sort_by { |file, _| [file.match?(/Regular/) ? 0 : 1, file] }.first(8).each do |file, index|
          font = try(file, index)
          return font if font&.glyph(codepoint)
        end
        nil
      end

      def match(pattern)
        fontconfig("fc-match", "-f", "%{file}\t%{index}\n", pattern).each do |file, index|
          font = try(file, index)
          return font if font
        end
        nil
      end

      def fontconfig(*command)
        out, status = Open3.capture2(*command, err: File::NULL)
        return [] unless status.success?

        # The upper half of the index is a variable-font instance.
        out.lines(chomp: true).map { |line| line.split("\t") }.map { |file, index| [file, index.to_i & 0xFFFF] }.uniq
      rescue SystemCallError
        []
      end

      def scan(bold)
        files = DIRECTORIES.flat_map { |dir| Dir.glob(File.join(File.expand_path(dir), "**/*.{ttf,ttc,otf,TTF}")) }.sort
        KNOWN.each do |name|
          matches = files.grep(name)
          matches = matches.sort_by { |f| f.match?(/Bold|W6/) == bold ? 0 : 1 }
          matches.each { |file| (font = try(file)) && (return font) }
        end
        nil
      end

      def try(file, index = 0)
        Sfnt.new(file, index)
      rescue Error
        nil
      end

      private_class_method :match, :fontconfig, :scan, :try
    end
  end
end
