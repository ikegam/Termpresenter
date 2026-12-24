# frozen_string_literal: true

require "test_helper"

class MarkdownTest < Minitest::Test
  include Helpers

  def blocks(text)
    markdown(text).slides.first.blocks
  end

  def styles(text)
    Text.segments(Inline.parse(text))
  end

  def test_front_matter_and_separators
    deck = markdown("---\ntitle: 題\ntime: 5\n---\n# A\n\n---\n# B\n")
    assert_equal({ "title" => "題", "time" => 5 }, deck.meta)
    assert_equal %w[A B], deck.slides.map(&:title)
  end

  def test_leading_separator_is_not_front_matter
    assert_equal %w[A B], markdown("---\n# A\n---\n# B").slides.map(&:title)
  end

  def test_bad_front_matter_is_our_error
    assert_raises(Error) { markdown("---\na: [\n---\n") }
  end

  def test_separator_inside_a_fence_or_comment
    deck = markdown("# A\n```\n---\n```\n<!--\n---\n-->\n")
    assert_equal 1, deck.slides.size
    assert_equal ["---"], deck.slides[0].blocks[1].lines
    assert_equal "---", deck.slides[0].notes
  end

  def test_notes_and_pauses
    slide = markdown("- a\n<!-- pause -->\n- b\n<!-- note: 話す -->").slides.first
    assert_equal [0, 1], slide.blocks.map(&:step)
    assert_equal 1, slide.steps
    assert_equal "話す", slide.notes
  end

  def test_incremental_lists
    assert_equal 2, markdown("---\nincremental: true\n---\n- a\n- b").slides.first.steps
  end

  def test_lists
    items = blocks("- a\n    - b\n        1. c\n- d\n  more\n- [x] e")
    assert_equal [0, 1, 2, 0, 0], items.map(&:depth)
    assert_equal [nil, nil, "1.", nil, "✓"], items.map(&:marker)
    assert_equal "d more", string(items[3].atoms)
  end

  def test_japanese_lines_join_without_a_space
    assert_equal "日本語です and more", string(blocks("日本語\nです and\nmore").first.atoms)
  end

  def test_hard_break
    assert_equal "a\nb", string(blocks("a  \nb").first.atoms)
  end

  def test_table
    table = blocks("| a | b |\n|:-:|--:|\n| 1 | x\\|y |\n| 2 |").first
    assert_equal %i[center right], table.aligns
    assert_equal [%w[a b], ["1", "x|y"], ["2", ""]], (table.rows.map { |row| row.map { |cell| string(cell) } })
  end

  def test_figure_path_is_relative_to_the_file
    assert_equal "/tmp/img/a b.png", blocks("![x](<img/a b.png>)").first.path
  end

  def test_inline
    assert_equal [["a ", :text], ["b", :strong], [" c", :text]], styles("a **b** c")
    assert_equal [["snake_case_name", :text]], styles("snake_case_name")
    assert_equal [["i", :em], [" ", :text], ["x*y*", :code]], styles("_i_ `x*y*`")
    assert_equal [["link", :link], [" * 2 * 3", :text]], styles("[link](http://x) * 2 * 3")
    assert_equal [["*a* & b", :text]], styles("\\*a\\* &amp; b")
  end

  def test_inline_always_keeps_going
    ["**", "`", "[a](", "*a", "~~", "<", "\\", "![", "_ _"].each { |s| assert_equal s, string(Inline.parse(s)) }
  end
end
