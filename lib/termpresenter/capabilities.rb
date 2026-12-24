# frozen_string_literal: true

module Termpresenter
  # What the terminal can show.
  class Capabilities
    MODES = [:auto, *Mosaic::ALL.keys].freeze

    # How pictures are shown: by the terminal itself (kitty, sixel), as coloured
    # blocks, or not at all, with the comment written in their place.
    IMAGES = %i[auto kitty sixel blocks text].freeze
    CONSOLES = /\A(linux|fbterm|jfbterm|yaft|bterm|dumb|vt\d+)/

    # cell: width and height of a character in pixels.
    attr_reader :mode, :depth, :light, :images, :cell

    # depth: 24, 8, 4 or 0 bits of colour.
    def initialize(mode: :auto, depth: 0, light: false, utf8: true, images: :blocks, cell: [10, 20], console: false)
      @given = { mode: mode, depth: depth, light: light, utf8: utf8, images: images, cell: cell, console: console }
      @utf8 = utf8 && mode != :ascii
      @mode = @utf8 ? mode : :ascii
      @depth = depth
      @light = light
      @images = images
      @cell = cell
      @console = console
    end

    # The same terminal, but for some details.
    def with(**changes)
      Capabilities.new(**@given, **changes)
    end

    def self.detect(env = ENV, mode: :auto, light: nil, color: nil, images: :auto)
      mode = :half if mode == :auto && env["TERM"] == "linux" # its font has little else
      locale = [env["LC_ALL"], env["LC_CTYPE"], env["LANG"]].find { |v| v && !v.empty? }
      images = graphical?(env) ? :blocks : :text if images == :auto
      new(mode: mode, images: images, console: env["TERM"] == "linux", utf8: locale.to_s.match?(/utf-?8/i),
          depth: color == false ? 0 : color_depth(env, color),
          light: light.nil? ? env["COLORFGBG"].to_s.match?(/;(7|15)\z/) : light)
    end

    # Whether the terminal is a window under X, Wayland or macOS, as opposed to a
    # framebuffer console or a real terminal, where pictures cannot be shown.
    def self.graphical?(env = ENV)
      return false if env["TERM"].to_s.match?(CONSOLES)
      return true if %w[WAYLAND_DISPLAY DISPLAY].any? { |name| !env[name].to_s.empty? }

      # Over SSH the display is out of sight, but TERM came along and is no console.
      !env["SSH_CONNECTION"].to_s.empty? || RUBY_PLATFORM.include?("darwin")
    end

    def self.color_depth(env, wanted)
      term = env["TERM"].to_s
      return 0 if !wanted && env.key?("NO_COLOR") && !env["NO_COLOR"].empty?
      return wanted ? 4 : 0 if term.empty? || term.match?(/\A(dumb|vt\d+)/)
      return 24 if env["COLORTERM"].to_s.match?(/truecolor|24bit/) || term.match?(/direct|kitty|ghostty|alacritty|foot/)

      term.include?("256") ? 8 : 4
    end
    private_class_method :color_depth

    def utf8?
      @utf8
    end

    def color?
      @depth.positive?
    end

    # The mosaic for text whose em is this many rows tall. Blocks look solid but
    # are coarse; small text needs the finer dots of braille.
    def mosaic(em_rows)
      return Mosaic[@mode] unless @mode == :auto
      em_rows >= 6.5 ? Mosaic[:quad] : Mosaic[:braille]
    end

    # Whether the text can be printed as it is.
    def printable?(string)
      return string.ascii_only? unless @utf8

      # The Linux console knows box drawing, but no kanji.
      !@console || Text.width(string) == string.length
    end
  end
end
