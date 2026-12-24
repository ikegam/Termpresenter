# frozen_string_literal: true

module Termpresenter
  # A talk: a Markdown file, or a directory of .md, .txt and image files that
  # are shown in the order of their names.
  class Deck
    MARKDOWN = %w[.md .markdown].freeze
    TEXT = %w[.txt].freeze

    attr_reader :path, :slides, :meta

    def initialize(path)
      @path = File.expand_path(path)
      raise Error, "no such file or directory: #{path}" unless File.exist?(@path)

      @meta = {}
      @files = files
      @stamp = stamp(@files)
      @slides = @files.flat_map { |file| read(file) }
      raise Error, "no slides in #{path}" if @slides.empty?
    rescue SystemCallError => e
      raise Error, "cannot read #{path}: #{e.message}"
    end

    def title
      (@meta["title"] || File.basename(@path, ".*")).to_s
    end

    def [](index)
      @slides[index]
    end

    def size
      @slides.size
    end

    # True when the files on disk are no longer the ones that were read.
    def stale?
      stamp(files) != @stamp
    rescue SystemCallError
      false # an editor is swapping the file; look again later
    end

    private

    def files
      return [@path] if File.file?(@path)

      Dir.children(@path).reject { |name| name.start_with?(".") }.sort
         .map { |name| File.join(@path, name) }
         .select { |file| known?(file) && File.file?(file) }
    end

    def known?(file)
      (MARKDOWN + TEXT + Image::EXTENSIONS).include?(File.extname(file).downcase)
    end

    def stamp(files)
      files.map do |file|
        stat = File.stat(file)
        [file, stat.mtime, stat.size]
      end
    end

    def read(file)
      extension = File.extname(file).downcase
      if TEXT.include?(extension) then [PlainText.slide(Text.decode(File.binread(file)))]
      elsif Image::EXTENSIONS.include?(extension)
        name = File.basename(file)
        [Slide.new([Block::Figure.new(0, file, name)], title: name)]
      else
        markdown = Markdown.new(Text.decode(File.binread(file)), dir: File.dirname(file), name: File.basename(file))
        @meta = markdown.meta.merge(@meta)
        markdown.slides
      end
    end
  end
end
