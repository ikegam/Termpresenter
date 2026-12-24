# frozen_string_literal: true

require "test_helper"

class LayoutTest < Minitest::Test
  include Helpers

  def render(text, cols: 80, rows: 24, fonts: BoxFonts.new, mode: :auto, **options)
    slide = text.is_a?(Slide) ? text : markdown(text).slides.first
    plain(Layout.new(fonts: fonts, caps: Capabilities.new(mode: mode)).render(slide, cols, rows, **options))
  end

  def test_short_text_is_big_and_long_text_is_not
    assert_operator render("# Hi").count { |line| line.include?("█") }, :>, 6
    assert_includes render("word " * 200).join, "word word"
  end

  def test_nothing_is_wider_than_the_screen
    text = "# 見出し Heading\n\n#{"長い文章です。" * 9}\n\n| a | b |\n|---|---|\n| #{"x" * 99} | 表 |\n\n```\n#{"y" * 200}\n```"
    [20, 40, 80, 200].each do |cols|
      Mosaic::ALL.each_key do |mode|
        assert_operator render(text, cols: cols, mode: mode).map { |line| Text.width(line) }.max, :<=, cols, "#{mode} #{cols}"
      end
    end
  end

  def test_short_slides_fit
    text = "## 見出し\n\n- いち\n- に\n- さん"
    [[40, 12], [80, 24], [130, 36], [250, 70]].each do |cols, rows|
      assert_operator render(text, cols: cols, rows: rows).size, :<=, rows
    end
  end

  def test_steps_do_not_move_anything
    text = "- one\n<!-- pause -->\n- two"
    all = render(text, fonts: NoFonts.new)
    first = render(text, fonts: NoFonts.new, step: 0)
    assert_equal all.size, first.size
    assert_equal all.index { |l| l.include?("one") }, first.index { |l| l.include?("one") }
    refute_includes first.join, "two"
  end

  def test_no_lonely_letter_on_the_last_line
    render("- ああああああああああああああああ", cols: 110, rows: 36).then do |lines|
      assert_operator lines.count { |line| line.include?("⣿") || line.include?("█") }, :<=, 9
    end
  end

  def test_ascii_mode_draws_what_the_terminal_cannot_print
    assert render("# 日本\n\n- 語", mode: :ascii).join.ascii_only?
  end

  def test_code_and_tables_grow_too
    ["```sh\nls\n```", "| a | b |\n|---|---|\n| 1 | 2 |"].each do |text|
      assert_operator render(text).count { |line| line.match?(/[█⣿]/) }, :>, 2
    end
    assert render("```\n日本\n```\n\n| 表 | b |\n|--|--|\n| 1 | 2 |", mode: :ascii).join.ascii_only?
  end

  def test_columns_stand_side_by_side
    text = "# T\n<!-- column -->\n- left\n<!-- column -->\n- right\n<!-- pause -->\n- late\n<!-- /columns -->\nbelow"
    lines = render(text, fonts: NoFonts.new)
    assert_equal 1, lines.count { |line| line.match?(/left.*right/) }
    assert_match(/\A  below/, lines.last)
    first = render(text, fonts: NoFonts.new, step: 0)
    assert_equal lines.size, first.size
    refute_includes first.join, "late"
  end

  def test_missing_image_is_reported_on_the_slide
    assert_includes render("![図](nope.png)").join, "図: cannot read image"
  end

  def figure(images)
    slide = Slide.new([Block::Figure.new(0, File.expand_path("../images/resistor.png", __dir__), "抵抗")])
    Layout.new(fonts: NoFonts.new, caps: Capabilities.new(images: images, depth: 24)).render(slide, 80, 24)
  end

  def test_comment_stands_in_for_a_picture
    assert_includes plain(figure(:text)).join, "[抵抗]"
    refute_includes plain(figure(:blocks)).join, "抵抗"
  end

  def test_real_pictures_are_drawn_by_the_terminal
    { kitty: "\e_Ga=T,f=100,", sixel: "\eP0;1;0q" }.each do |kind, start|
      screen = Term::Screen.new(80, 25, Theme.new(:mono))
      figure(kind).each_with_index { |line, y| screen.put(0, y, line) }
      assert_includes screen.flush, start
      figure = screen.instance_variable_get(:@images)
      assert_empty screen.flush
      screen.clear
      assert_includes screen.flush, "\e[2J"
      assert_equal 1, figure.size
    end
  end

  def test_old_text_slides
    slide = PlainText.slide("題\n-ひとつ\n  -a")
    assert_equal ["題", "・ひとつ", "  -a"], (slide.blocks.first.lines.map { |line| string(line) })
    assert_equal ["題", "・ひとつ", "  -a"], render(slide, fonts: NoFonts.new).reject(&:empty?).map { |l| l.sub(/\A {36}/, "") }
  end
end
