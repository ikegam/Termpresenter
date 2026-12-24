# frozen_string_literal: true

module Termpresenter
  # Character widths, clean-up of untrusted text, and line breaking.
  module Text
    # A grapheme cluster, the style it is drawn in, and where it links to.
    Atom = Struct.new(:char, :style, :url)

    WIDE = [
      0x1100..0x115F, 0x231A..0x231B, 0x2329..0x232A, 0x23E9..0x23EC, 0x23F0..0x23F0,
      0x23F3..0x23F3, 0x25FD..0x25FE, 0x2614..0x2615, 0x2648..0x2653, 0x267F..0x267F,
      0x2693..0x2693, 0x26A1..0x26A1, 0x26AA..0x26AB, 0x26BD..0x26BE, 0x26C4..0x26C5,
      0x26CE..0x26CE, 0x26D4..0x26D4, 0x26EA..0x26EA, 0x26F2..0x26F3, 0x26F5..0x26F5,
      0x26FA..0x26FA, 0x26FD..0x26FD, 0x2705..0x2705, 0x270A..0x270B, 0x2728..0x2728,
      0x274C..0x274C, 0x274E..0x274E, 0x2753..0x2755, 0x2757..0x2757, 0x2795..0x2797,
      0x27B0..0x27B0, 0x27BF..0x27BF, 0x2B1B..0x2B1C, 0x2B50..0x2B50, 0x2B55..0x2B55,
      0x2E80..0x303E, 0x3041..0xA4CF, 0xA960..0xA97F, 0xAC00..0xD7A3, 0xF900..0xFAFF,
      0xFE10..0xFE19, 0xFE30..0xFE6F, 0xFF00..0xFF60, 0xFFE0..0xFFE6, 0x16FE0..0x18DFF,
      0x1AFF0..0x1B2FF, 0x1F004..0x1F004, 0x1F0CF..0x1F0CF, 0x1F18E..0x1F18E,
      0x1F191..0x1F19A, 0x1F200..0x1F320, 0x1F32D..0x1F335, 0x1F337..0x1F37C,
      0x1F37E..0x1F393, 0x1F3A0..0x1F3CA, 0x1F3CF..0x1F3D3, 0x1F3E0..0x1F3F0,
      0x1F3F4..0x1F3F4, 0x1F3F8..0x1F43E, 0x1F440..0x1F440, 0x1F442..0x1F4FC,
      0x1F4FF..0x1F53D, 0x1F54B..0x1F54E, 0x1F550..0x1F567, 0x1F57A..0x1F57A,
      0x1F595..0x1F596, 0x1F5A4..0x1F5A4, 0x1F5FB..0x1F64F, 0x1F680..0x1F6C5,
      0x1F6CC..0x1F6CC, 0x1F6D0..0x1F6D2, 0x1F6D5..0x1F6D7, 0x1F6DC..0x1F6DF,
      0x1F6EB..0x1F6EC, 0x1F6F4..0x1F6FC, 0x1F7E0..0x1F7EB, 0x1F7F0..0x1F7F0,
      0x1F90C..0x1F93A, 0x1F93C..0x1F945, 0x1F947..0x1F9FF, 0x1FA70..0x1FAFF,
      0x20000..0x3FFFD
    ].freeze
    ZERO = /\A[\p{Mn}\p{Me}\p{Cf}]\z/

    # Characters that may not start, or end, a line in Japanese typesetting.
    NO_START = /\A[、。，．,.:;：；!?！？)\]}）］｝」』】〉》〕’”ー々ゝゞぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ・…‥％%]/
    NO_END = /[(\[{（［｛「『【〈《〔‘“]\z/

    ESCAPES = /\e(?:\[[0-?]*[ -\/]*[@-~]|[\]PX^_].*?(?:\a|\e\\|\z)|[ -\/]*[0-~]?)/m

    @widths = {}

    module_function

    def width(string)
      return string.length if string.ascii_only?

      string.each_grapheme_cluster.sum { |char| char_width(char) }
    end

    # Width in cells of one grapheme cluster.
    def char_width(char)
      cache = Text.instance_variable_get(:@widths)
      cache[char] ||= measure(char)
    end

    def measure(char)
      return 2 if char.include?("\uFE0F") && !char.match?(/\A[0-9#*]/)

      char.each_char.map { |c| codepoint_width(c) }.max || 0
    end

    def codepoint_width(char)
      code = char.ord
      return 1 if code.between?(0x20, 0x7E)
      return 0 if char.match?(ZERO)

      range = WIDE.bsearch { |r| r.end >= code }
      range&.cover?(code) ? 2 : 1
    end

    # Makes text safe to put on the screen: no escape sequences, no control
    # characters, no tabs, and composed kana (macOS likes to decompose them).
    def clean(string)
      text = string.encode("UTF-8", invalid: :replace, undef: :replace).scrub("?")
      text = text.gsub(/\r\n?/, "\n").gsub(ESCAPES, "")
      text = text.gsub(/^.*\t.*$/) { |line| expand_tabs(line) }
      text.gsub(/[\p{Cc}\u202A-\u202E\u2066-\u2069&&[^\n]]/, "").unicode_normalize(:nfc)
    end

    def expand_tabs(line, size = 4)
      line.split("\t", -1).reduce { |out, part| out + (" " * (size - (width(out) % size))) + part }
    end

    # Reads bytes of unknown vintage: UTF-8 first, then the Japanese encodings.
    def decode(bytes)
      text = bytes.dup.force_encoding("UTF-8")
      text = text.delete_prefix("\uFEFF") if text.valid_encoding?
      return clean(text) if text.valid_encoding?

      legacy = %w[EUC-JP Windows-31J].map { |name| bytes.dup.force_encoding(name) }.find(&:valid_encoding?)
      clean(legacy || text)
    end

    def truncate(string, cols, ellipsis: "…")
      return string if width(string) <= cols

      room = cols - width(ellipsis)
      return "" if room.negative?

      used = 0
      kept = string.each_grapheme_cluster.take_while { |char| (used += char_width(char)) <= room }
      kept.join + ellipsis
    end

    def atoms(string, style = :text)
      string.each_grapheme_cluster.map { |char| Atom.new(char, style) }
    end

    # Joins neighbouring atoms of one style into [string, style] segments.
    def segments(atoms)
      atoms.chunk_while { |a, b| a.style == b.style }
           .map { |run| [run.map(&:char).join, run.first.style] }
    end

    # Greedy line breaking. The block measures one atom. Returns the lines and
    # whether some unit was too wide and had to be cut in the middle.
    def wrap(atoms, limit, &measure)
      measure ||= ->(atom) { char_width(atom.char) }
      lines = []
      cut = false
      atoms.slice_when { |a, _| a.char == "\n" }.each do |paragraph|
        paragraph = paragraph[0...-1] if paragraph.last.char == "\n"
        broken, was_cut = wrap_paragraph(paragraph, limit, measure)
        lines.concat(broken)
        cut ||= was_cut
      end
      [lines.empty? ? [[]] : lines, cut]
    end

    def wrap_paragraph(atoms, limit, measure)
      lines = [[]]
      used = 0
      cut = false
      units(atoms).each do |unit|
        size = unit.sum(&measure)
        blank = unit.first.char.match?(/\A[ \u3000]/)
        if used + size > limit && !lines.last.empty?
          trim(lines.last)
          lines << []
          used = 0
          next if blank
        end
        if size > limit
          cut = true unless blank
          unit.each do |atom|
            step = measure.call(atom)
            if used + step > limit && !lines.last.empty?
              lines << []
              used = 0
            end
            lines.last << atom
            used += step
          end
        else
          lines.last.concat(unit)
          used += size
        end
      end
      trim(lines.last)
      [lines, cut]
    end

    def trim(line)
      line.pop while line.last&.char == " "
    end

    # Splits atoms into pieces that must stay on one line: a run of spaces, a
    # Latin word, or a single CJK character with the punctuation that clings to it.
    def units(atoms)
      atoms.slice_when { |a, b| break_between?(a.char, b.char) }.to_a
    end

    def break_between?(left, right)
      space = left == " "
      return false if space && right == " "
      return true if space || right == " "
      return false if right.match?(NO_START) || left.match?(NO_END)

      char_width(left) == 2 || char_width(right) == 2
    end

    private_class_method :measure, :wrap_paragraph, :trim, :units, :break_between?
  end
end
