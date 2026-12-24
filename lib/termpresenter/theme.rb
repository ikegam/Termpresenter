# frozen_string_literal: true

module Termpresenter
  # Maps style names to SGR parameters.
  class Theme
    BASE = {
      text: "", strong: "1", em: "3", strike: "9", heading: "1", bullet: "", code: "", link: "4",
      quote: "", dim: "2", border: "2", error: "1", bar: "7", select: "7", notes: "",
      keyword: "1", string: "", comment: "2", number: ""
    }.freeze

    THEMES = {
      # The 16 colours the terminal's owner already chose.
      terminal: {
        strong: "1;33", heading: "1;36", bullet: "36", code: "32", link: "4;34", quote: "35",
        dim: "90", border: "90", error: "1;31", keyword: "35", string: "32", comment: "90", number: "33"
      },
      ocean: {
        text: "38;5;252", strong: "1;38;5;222", heading: "1;38;5;81", bullet: "38;5;39", code: "38;5;115",
        link: "4;38;5;75", quote: "38;5;146", dim: "38;5;243", border: "38;5;240", error: "1;38;5;203",
        keyword: "38;5;75", string: "38;5;115", comment: "38;5;243", number: "38;5;222"
      },
      sakura: {
        strong: "1;38;5;211", heading: "1;38;5;205", bullet: "38;5;211", code: "38;5;108",
        link: "4;38;5;139", quote: "38;5;139", dim: "38;5;245", border: "38;5;182", error: "1;38;5;160",
        keyword: "38;5;169", string: "38;5;108", comment: "38;5;245", number: "38;5;173"
      },
      # For those who miss the glow.
      amber: BASE.keys.to_h { |k| [k, "38;5;214"] }.merge(
        heading: "1;38;5;220", strong: "1;38;5;220", dim: "38;5;136", border: "38;5;136",
        comment: "38;5;136", bar: "38;5;214;7", select: "38;5;214;7", link: "4;38;5;214"
      ),
      green: BASE.keys.to_h { |k| [k, "38;5;40"] }.merge(
        heading: "1;38;5;46", strong: "1;38;5;46", dim: "38;5;28", border: "38;5;28",
        comment: "38;5;28", bar: "38;5;40;7", select: "38;5;40;7", link: "4;38;5;40"
      ),
      mono: {}
    }.freeze

    NAMES = THEMES.keys.freeze

    def initialize(name, color: true)
      styles = THEMES.fetch(name.to_sym) { raise Error, "unknown theme: #{name} (#{NAMES.join(", ")})" }
      @styles = BASE.merge(color ? styles : {})
    end

    # Symbols are looked up; strings are SGR parameters already (image pixels).
    def sgr(style)
      style.is_a?(String) ? style : @styles.fetch(style, "")
    end
  end
end
