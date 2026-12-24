# frozen_string_literal: true

require "test_helper"

class HtmlTest < Minitest::Test
  include Helpers

  def html(text)
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.expand_path("../images/resistor.png", __dir__), dir)
      File.write("#{dir}/a.md", text)
      Html.new(Deck.new("#{dir}/a.md")).to_s
    end
  end

  def test_everything_is_escaped
    page = html("# <script>x</script>\n\n[a](javascript:alert) `<b>` [\"q\"](http://x/?a&b\"c)\n\n![\"<i>](nope.png)")
    refute_includes page, "<script>x"
    refute_includes page, "javascript:"
    refute_includes page, "<b>"
    refute_includes page, "<i>]"
    assert_includes page, '<a href="http://x/?a&amp;b&quot;c">'
  end

  def test_pictures_go_in_and_notes_stay_out
    page = html("- a\n<!-- pause -->\n- b\n\n![x](resistor.png)\n<!-- secret -->")
    assert_includes page, "data:image/png;base64,iVBOR"
    assert_includes page, 'data-step="1"'
    refute_includes page, "secret"
  end
end
