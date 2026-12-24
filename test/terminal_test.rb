# frozen_string_literal: true

require "test_helper"

class TerminalTest < Minitest::Test
  include Helpers

  def screen(cols = 6, rows = 1)
    Term::Screen.new(cols, rows, Theme.new(:mono, color: false))
  end

  def test_only_changes_are_sent
    s = screen
    s.put(0, 0, [["abcdef", :text]])
    assert_includes s.flush, "abcdef"
    assert_empty s.flush
    s.put(2, 0, [["X", :text]])
    assert_equal "\e[?2026h\e[1;3H\e[0mX\e[0m\e[?2026l", s.flush
  end

  def test_wide_characters_are_never_halved
    s = screen(5)
    s.put(0, 0, [["日本語", :text]])
    assert_includes s.flush, "日本"
    s.put(1, 0, [["x", :text]])
    assert_includes s.flush, " x"
    s.put(4, 0, [["日", :text]])
    assert_empty s.flush
  end

  def test_keys
    reader, writer = IO.pipe
    keyboard = Term::Keyboard.new(reader)
    writer << "nあ\e[C\e[5~\r\x7F\e[99z\e"
    keys = Array.new(8) { keyboard.read(1) }
    assert_equal ["n", "あ", :right, :page_up, :enter, :backspace, :unknown, :escape], keys
    assert_nil keyboard.read(0)
    writer.close
    assert_equal :hangup, keyboard.read(1)
  end
end
