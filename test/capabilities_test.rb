# frozen_string_literal: true

require "test_helper"

class CapabilitiesTest < Minitest::Test
  include Helpers

  def images(**env)
    Capabilities.detect(env.transform_keys(&:to_s).merge("LANG" => "ja_JP.UTF-8")).images
  end

  def test_pictures_need_a_window_system
    assert_equal :blocks, images(TERM: "foot", WAYLAND_DISPLAY: "wayland-1")
    assert_equal :blocks, images(TERM: "xterm-256color", DISPLAY: ":0")
    assert_equal :blocks, images(TERM: "xterm-256color", SSH_CONNECTION: "a b c d")
    assert_equal :text, images(TERM: "linux")
    assert_equal :text, images(TERM: "linux", DISPLAY: ":0")
    assert_equal :text, images(TERM: "linux", SSH_CONNECTION: "a b c d")
    assert_equal :text, images(TERM: "vt100", DISPLAY: ":0")
  end

  def test_tmux_on_the_console
    skip "macOS always has windows" if RUBY_PLATFORM.include?("darwin")

    assert_equal :text, images(TERM: "tmux-256color")
  end

  def test_linux_console_cannot_print_kanji
    caps = Capabilities.detect({ "TERM" => "linux", "LANG" => "ja_JP.UTF-8" })
    refute caps.printable?("漢字")
    assert caps.printable?("│ ok")
    assert_equal :half, caps.mode
  end

  def test_with_changes_only_what_is_said
    caps = Capabilities.new(mode: :half, depth: 24, utf8: true).with(images: :kitty)
    assert_equal [:half, 24, :kitty], [caps.mode, caps.depth, caps.images]
  end
end
