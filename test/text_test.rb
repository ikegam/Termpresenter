# frozen_string_literal: true

require "test_helper"

class TextTest < Minitest::Test
  include Helpers

  def wrap(string, width)
    lines, cut = Text.wrap(Text.atoms(string), width)
    [lines.map { |line| string(line) }, cut]
  end

  def test_width
    assert_equal 5, Text.width("hello")
    assert_equal 6, Text.width("日本語")
    assert_equal 1, Text.width("e\u0301")
    assert_equal 2, Text.width("👨‍👩‍👧")
    assert_equal 1, Text.width("─")
  end

  def test_clean_removes_what_could_drive_the_terminal
    assert_equal "red title x", Text.clean("\e[31mred\e[0m \e]0;evil\atitle\x07 x\x00")
    assert_equal "a   b\nab  c", Text.clean("a\tb\r\nab\tc")
    assert_equal "が", Text.clean("か\u3099")
    refute_includes Text.clean("\e\e[[2J\u009B2J"), "\e"
  end

  def test_decode_old_japanese_files
    assert_equal "日本語", Text.decode("日本語".encode("EUC-JP").b)
    assert_equal "はじめての", Text.decode("はじめての".encode("Windows-31J").b)
    assert_equal "日本語", Text.decode("\uFEFF日本語".b)
  end

  def test_wrap_words
    assert_equal [["the quick", "brown fox"], false], wrap("the quick brown fox", 10)
    assert_equal [%w[abcd efgh], true], wrap("abcdefgh", 4)
    assert_equal [["a", "", "b"], false], wrap("a\n\nb", 10)
  end

  def test_wrap_japanese_keeps_punctuation_off_the_line_start
    assert_equal ["今日は", "晴れ。"], wrap("今日は晴れ。", 6).first
    assert_equal ["今日", "は、雨"], wrap("今日は、雨", 6).first
    assert_equal ["あい", "「う」"], wrap("あい「う」", 6).first
  end

  def test_truncate
    assert_equal "日本…", Text.truncate("日本語です", 5)
    assert_equal "日本", Text.truncate("日本", 4)
  end
end
