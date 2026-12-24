# frozen_string_literal: true

require "test_helper"

class FontTest < Minitest::Test
  include Helpers

  def test_square_covers_its_area
    glyph = Font::Rasterizer.render([[0, 0, 4, 0, 4, 4, 0, 4]], 0.5, 0.625)
    assert_in_delta 5.0, glyph.coverage.sum, 0.001
    assert_equal(-3, glyph.top)
  end

  def test_hole_stays_empty
    glyph = Font::Rasterizer.render([[0, 0, 9, 0, 9, 9, 0, 9], [3, 3, 3, 6, 6, 6, 6, 3]], 1, 1)
    assert_in_delta 72.0, glyph.coverage.sum, 0.001
    assert_in_delta 0.0, glyph.coverage[(4 * glyph.width) + 4], 0.001
  end

  def test_not_a_font
    assert_raises(Error) { Font::Sfnt.new(__FILE__) }
  end

  def test_installed_font_has_kanji
    fonts = Font::FontSet.new
    skip "no fonts here" unless fonts.available?

    fonts.each_bitmap("語", 40, 40) { |glyph, _| assert_operator glyph.coverage.sum, :>, 200 }
    assert_in_delta 1.0, fonts.advance("語"), 0.1
  end
end
