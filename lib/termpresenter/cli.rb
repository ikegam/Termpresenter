# frozen_string_literal: true

require "optparse"

module Termpresenter
  # The tmptr command.
  class CLI
    Options = Struct.new(:caps, :theme, :fonts, :duration, :start, :watch)

    # What is presented when nothing is named.
    DEFAULTS = ["presen.md", "presen", File.expand_path("../../presen.md", __dir__)].freeze

    def self.start(argv)
      RubyVM::YJIT.enable if defined?(RubyVM::YJIT.enable)
      # Slides are UTF-8 even when the terminal's locale is not.
      Encoding.default_external = Encoding::UTF_8
      new(argv.map { |arg| arg.dup.force_encoding(Encoding::UTF_8) }).run
    rescue Error, OptionParser::ParseError => e
      warn "tmptr: #{e.message}"
      1
    rescue Interrupt
      130
    rescue Errno::EPIPE
      0
    end

    def initialize(argv)
      @given = {}
      @action = :present
      @start = 1
      @watch = true
      paths = parser.parse(argv)
      raise Error, "one presentation at a time, please" if paths.size > 1

      @path = paths.first || @directory || DEFAULTS.find { |path| File.exist?(path) }
    end

    # Returns the exit status.
    def run
      case @action
      when :version then puts "TermPresenter #{VERSION}"
      when :help then puts parser.help
      else
        deck = Deck.new(@path)
        options = options(deck.meta)
        send(@action, deck, options)
      end
      0
    end

    private

    def parser
      @parser ||= OptionParser.new do |o|
        o.banner = <<~TEXT
          Usage: tmptr [options] [FILE.md | DIRECTORY]

          Presents a Markdown file, or a directory of .md, .txt and image files
          (default: presen.md or presen/ here, or else the sample). Press ? during the presentation for the keys.

        TEXT
        o.on("-d", "--directory DIR", "same as giving DIR as the argument") { |v| @directory = v }
        o.on("-s", "--start N", Integer, "start at slide N") { |v| @start = v }
        o.on("-t", "--time MINUTES", "planned length, shown on the clock") { |v| @given[:time] = v }
        o.on("-n", "--notes", "speaker's view: follow the talk running elsewhere") { @action = :notes }
        o.separator ""
        o.on("-m", "--mode MODE", Capabilities::MODES, "how letters are drawn: #{Capabilities::MODES.join(", ")}") { |v| @given[:mode] = v }
        o.on("-i", "--images HOW", Capabilities::IMAGES, "how pictures are shown: #{Capabilities::IMAGES.join(", ")}") { |v| @given[:images] = v }
        o.on("-T", "--theme THEME", "colours: #{Theme::NAMES.join(", ")}") { |v| @given[:theme] = v }
        o.on("-f", "--font FONT", "font file (FILE or FILE:INDEX) or family name") { |v| @given[:font] = v }
        o.on("--[no-]light", "the terminal has a light background") { |v| @given[:light] = v }
        o.on("--[no-]color", "force or forbid colours") { |v| @given[:color] = v }
        o.on("--no-watch", "do not reload when the files change") { @watch = false }
        o.separator ""
        o.on("-p", "--print", "write the slides to standard output") { @action = :print }
        o.on("--size COLSxROWS", /\A(\d+)x(\d+)\z/, "slide size for --print") { |_, c, r| @size = [c.to_i, r.to_i] }
        o.on("--html", "write one HTML file, for handing out or printing, to standard output") { @action = :html }
        o.on("-l", "--list", "list the slides") { @action = :list }
        o.on("-v", "--version", "show the version") { @action = :version }
        o.on("-h", "--help", "show this help") { @action = :help }
      end
    end

    # The command line wins over the front matter.
    def options(meta)
      color = @given[:color]
      color = false if color.nil? && @action == :print && !$stdout.tty?
      mode = (@given[:mode] || meta["mode"] || :auto).to_sym
      images = (@given[:images] || meta["images"] || :auto).to_sym
      raise Error, "unknown mode: #{mode} (#{Capabilities::MODES.join(", ")})" unless Capabilities::MODES.include?(mode)
      raise Error, "unknown images: #{images} (#{Capabilities::IMAGES.join(", ")})" unless Capabilities::IMAGES.include?(images)

      @probe = images == :auto && Capabilities.graphical?
      images = :blocks if @action == :print && %i[kitty sixel].include?(images)
      caps = Capabilities.detect(mode: mode, images: images, light: @given.fetch(:light, meta["light"]), color: color)
      Options.new(
        caps,
        Theme.new(@given[:theme] || meta["theme"] || :terminal, color: caps.color?),
        Font::FontSet.new(name: @given[:font] || meta["font"]&.to_s),
        duration(@given[:time] || meta["time"]),
        @start,
        @watch
      )
    end

    def duration(value)
      return if value.nil?

      minutes = value.to_s[/\A(\d+(?:\.\d+)?)\s*(?:m|min|minutes)?\z/, 1]
      raise Error, "time should be a number of minutes: #{value}" unless minutes && minutes.to_f.positive?

      (minutes.to_f * 60).round
    end

    def present(deck, options)
      options.fonts.available? # report a bad font before the screen is taken over
      Term::Terminal.open do |terminal|
        images = terminal.probe_images if @probe
        options.caps = options.caps.with(images: images) if images
        App.new(@path, deck, terminal, options).run
      end
    end

    def notes(deck, options)
      Term::Terminal.open { |terminal| NotesApp.new(@path, deck, terminal, options).run }
    end

    def html(deck, _options)
      puts Html.new(deck).to_s
    end

    def list(deck, _options)
      deck.slides.each_with_index { |slide, i| puts format("%3d  %s", i + 1, slide.title) }
    end

    def print(deck, options)
      cols, rows = @size || ($stdout.tty? ? $stdout.winsize.reverse : [80, 24])
      raise Error, "size is too small" unless cols.between?(10, 1000) && rows.between?(3, 1000)

      layout = Layout.new(fonts: options.fonts, caps: options.caps)
      deck.slides.each_with_index do |slide, i|
        puts "" if i.positive?
        puts "--- #{i + 1}/#{deck.size} #{"-" * 20}"
        layout.render(slide, cols, rows).each { |line| puts paint(line, options) }
      end
    end

    def paint(line, options)
      return line.map(&:first).join.rstrip unless options.caps.color?

      line.map do |string, style|
        sgr = options.theme.sgr(style)
        sgr.empty? ? string : "\e[#{sgr}m#{string}\e[0m"
      end.join
    end
  end
end
