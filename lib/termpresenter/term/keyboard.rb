# frozen_string_literal: true

module Termpresenter
  module Term
    # Turns the bytes a terminal sends into keys: a String for a character, a
    # Symbol for everything else.
    class Keyboard
      SEQUENCES = {
        "[A" => :up, "[B" => :down, "[C" => :right, "[D" => :left, "[H" => :home, "[F" => :end,
        "OA" => :up, "OB" => :down, "OC" => :right, "OD" => :left, "OH" => :home, "OF" => :end,
        "[1~" => :home, "[7~" => :home, "[4~" => :end, "[8~" => :end, "[5~" => :page_up, "[6~" => :page_down,
        "[3~" => :delete, "[Z" => :back_tab
      }.freeze
      CONTROLS = {
        "\r" => :enter, "\n" => :enter, "\t" => :tab, "\x7F" => :backspace, "\b" => :backspace,
        "\x03" => :interrupt, "\x04" => :eof, "\x0C" => :redraw, "\x15" => :clear_line, "\x1A" => :suspend
      }.freeze
      ESCAPE_WAIT = 0.05

      def initialize(input)
        @input = input
        @buffer = "".b
        @closed = false
      end

      # The next key, or nil if none arrives in time. Also returns nil as soon as
      # one of the other IOs has something to read.
      def read(timeout, others = [])
        key = take
        return key if key
        return :hangup if @closed

        ready, = IO.select([@input, *others], nil, nil, timeout)
        return unless ready&.include?(@input)

        fill
        take || (@closed ? :hangup : nil)
      end

      # Collects raw input until it matches, or time is up. Returns what matched
      # and leaves the rest, which may be keys, in the buffer.
      def expect(pattern, timeout)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
        until (match = @buffer.match(pattern))
          left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
          return "" if left <= 0 || @closed || !IO.select([@input], nil, nil, left)

          fill
        end
        @buffer = match.pre_match + match.post_match
        match[0]
      end

      private

      # Reads without O_NONBLOCK, which would leak to every program on this tty.
      def fill
        @buffer << @input.readpartial(4096)
      rescue EOFError, Errno::EIO
        @closed = true
      end

      def take
        return if @buffer.empty?
        return escape if @buffer.getbyte(0) == 27

        length = case @buffer.getbyte(0)
                 when 0xC2..0xDF then 2
                 when 0xE0..0xEF then 3
                 when 0xF0..0xF4 then 4
                 else 1
                 end
        fill if @buffer.bytesize < length && IO.select([@input], nil, nil, ESCAPE_WAIT)
        char = @buffer.slice!(0, length).force_encoding("UTF-8")
        CONTROLS[char] || (char.valid_encoding? && !char.match?(/[[:cntrl:]]/) ? char : :unknown)
      end

      def escape
        fill if @buffer.bytesize == 1 && IO.select([@input], nil, nil, ESCAPE_WAIT)
        # A late answer to the question which pictures the terminal can show.
        return :unknown if @buffer.sub!(/\A\e[_P\]][^\e]*\e\\/n, "")

        sequence = @buffer[/\A\e(\[[0-?]*[ -\/]*[@-~]|O[ -~])/n, 1]
        unless sequence
          @buffer.slice!(0, 1)
          return :escape
        end
        @buffer.slice!(0, sequence.bytesize + 1)
        SEQUENCES[sequence] || :unknown
      end
    end
  end
end
