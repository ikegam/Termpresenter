# frozen_string_literal: true

require "io/console"

module Termpresenter
  module Term
    # Owns the tty: raw mode, the alternate screen, resizing, and giving it all
    # back whatever happens.
    class Terminal
      ENTER = "\e[?1049h\e[?25l\e[?7l"
      LEAVE = "\e[0m\e[?7h\e[?25h\e[?1049l"

      def self.open
        raise Error, "a presentation needs a terminal (use --print for plain output)" unless $stdin.tty? && $stdout.tty?

        terminal = new($stdin, $stdout)
        terminal.start
        begin
          yield terminal
        ensure
          terminal.stop
        end
      end

      def initialize(input, output)
        @input = input
        @output = output
        @keyboard = Keyboard.new(input)
      end

      def start
        @wake, @waker = IO.pipe
        @old_winch = trap("WINCH") { @waker.write_nonblock("!", exception: false) }
        enter
      end

      def stop
        leave
        trap("WINCH", @old_winch || "DEFAULT")
      end

      def size
        rows, cols = @output.winsize
        rows.positive? && cols.positive? ? [cols, rows] : [80, 24]
      end

      # Which kind of picture the terminal understands: :kitty, :sixel or nil. Any
      # terminal answers the last question, so there is no waiting for the others.
      def probe_images
        write("\e_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\e\\\e[16t\e[c")
        answer = @keyboard.expect(/(?:\e_G[^\e]*\e\\|\e\[6;\d+;\d+t)*\e\[\?[\d;]*c/n, 1.0)
        @cell = answer[/\e\[6;(\d+;\d+)t/n, 1]&.split(";")&.map(&:to_i)&.reverse
        return :kitty if answer.match?(/\e_G[^\e]*;OK/n)

        :sixel if answer[/\e\[\?([\d;]*)c/n, 1].to_s.split(";").drop(1).include?("4")
      end

      # Size of a character in pixels.
      def cell
        buffer = [0, 0, 0, 0].pack("S4")
        @output.ioctl(RUBY_PLATFORM.include?("darwin") ? 0x40087468 : 0x5413, buffer)
        rows, cols, width, height = buffer.unpack("S4")
        found = [width / cols, height / rows] if rows.positive? && cols.positive?
        found && found.all? { |n| n > 2 } ? found : @cell || [10, 20]
      rescue SystemCallError
        @cell || [10, 20]
      end

      def write(string)
        return if string.empty?

        @output.write(string)
        @output.flush
      end

      # A key, :resize, or nil on timeout or when one of the others is readable.
      def read(timeout, others = [])
        key = @keyboard.read(timeout, [@wake, *others])
        return key if key

        :resize if @wake.read_nonblock(64, exception: false).is_a?(String)
      end

      # Lends the terminal, in its normal state, to someone else.
      def lend
        leave
        yield
      ensure
        enter
      end

      # What Ctrl-Z would have done, had raw mode not swallowed it.
      def suspend
        lend do
          Process.kill("TSTP", 0)
          sleep 0.05 # the signal arrives while we sleep; we resume here
        end
      end

      private

      def enter
        @saved = @input.console_mode
        @input.raw!
        write(ENTER)
      end

      def leave
        write(LEAVE)
      ensure
        @input.console_mode = @saved if @saved
      end
    end
  end
end
