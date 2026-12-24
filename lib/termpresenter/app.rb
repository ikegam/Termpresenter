# frozen_string_literal: true

module Termpresenter
  # The presentation itself: keys in, slides out.
  class App
    KEYS = [
      ["n  space  enter  →  PgDn", "next"],
      ["p  backspace  ←  PgUp", "previous"],
      ["g / G", "first / last slide"],
      ["12 enter", "go to slide 12"],
      ["↑ ↓  j k", "scroll a long slide"],
      ["o", "overview"],
      ["/", "search (then N for the next match)"],
      ["c", "run a command in a window"],
      ["!", "run a command on the full terminal"],
      ["x", "run the shell script on this slide"],
      ["b  .", "blank the screen"],
      ["s", "strong: reverse video"],
      ["m", "change how letters are drawn"],
      ["i", "hide or show the bottom line"],
      ["t", "restart the clock"],
      ["l", "reload the slides"],
      ["r  Ctrl-L", "redraw"],
      ["Ctrl-Z", "suspend"],
      ["q", "quit"]
    ].freeze

    TICK = 0.25
    WATCH_EVERY = 1.0
    MESSAGE_TIME = 4.0

    def initialize(path, deck, terminal, options)
      @path = path
      @deck = deck
      @terminal = terminal
      @options = options
      @caps = options.caps.with(cell: terminal.cell)
      @screen = Term::Screen.new(*terminal.size, options.theme, utf8: @caps.utf8?)
      @index = (options.start - 1).clamp(0, deck.size - 1)
      @step = 0
      @scroll = 0
      @bar = true
      @number = +""
      @started_at = Time.now
      @checked_at = now
      @session = open_session
      build_layout
    end

    def run
      paint
      until @done
        key = wait
        handle(key) if key
        paint
      end
    ensure
      @session&.close
    end

    private

    def handle(key)
      return unblank if @blank

      if key.is_a?(String) && key.match?(/\A[0-9]\z/)
        @number << key
        return
      end
      number = @number
      @number = +""

      case key
      when :enter then number.empty? ? forward : go(number.to_i - 1)
      when "n", " ", :right, :page_down, :tab then forward
      when "p", :backspace, :left, :page_up, :back_tab then back
      when "g", :home then go(0)
      when "G", :end then number.empty? ? go(@deck.size - 1) : go(number.to_i - 1)
      when "j", :down then scroll(1)
      when "k", :up then scroll(-1)
      when "o" then overview
      when "/" then search(ask("/"))
      when "N" then search(@query)
      when "c" then run_in_window(ask("$ "))
      when "!" then run_on_terminal(ask("! "))
      when "x" then run_script
      when "b", "." then @blank = true
      when "s" then @screen.reverse = !@screen.reverse
      when "m" then change_mode
      when "i" then toggle_bar
      when "t" then restart_clock
      when "l" then reload
      when "r", :redraw then @screen.forget
      when "?", "h" then window("Keys", help_lines)
      when :suspend then suspend
      when "q", :interrupt, :eof, :hangup then @done = true
      end
    end

    # -- moving around

    def forward
      return show(@index, @step + 1) if @step < slide.steps
      return say("end of the presentation") if @index == @deck.size - 1

      show(@index + 1, 0)
    end

    def back
      return show(@index, @step - 1) if @step.positive?

      show(@index - 1, @deck[@index - 1].steps) if @index.positive?
    end

    def go(index)
      show(index.clamp(0, @deck.size - 1), 0)
    end

    def show(index, step)
      @scroll = 0 unless index == @index
      @index = index
      @step = step
      publish
    end

    def scroll(by)
      limit = [page.size - slide_rows, 0].max
      @scroll = (@scroll + by).clamp(0, limit)
    end

    def search(query)
      return if query.to_s.empty?

      @query = query
      wanted = query.downcase
      found = (1..@deck.size).map { |i| (@index + i) % @deck.size }
                             .find { |i| @deck[i].text.downcase.include?(wanted) }
      found ? show(found, @deck[found].steps) : say("not found: #{query}")
    end

    # -- the deck

    def reload(quiet: false)
      @deck = Deck.new(@path)
      @index = @index.clamp(0, @deck.size - 1)
      @step = @step.clamp(0, slide.steps)
      @pages = {}
      publish
      say("reloaded") unless quiet
    rescue Error => e
      say(e.message)
    end

    def watch
      return unless @options.watch && now - @checked_at >= WATCH_EVERY

      @checked_at = now
      return unless @deck.stale?

      reload(quiet: true)
      # A broken file is reported once, not every second.
      @checked_at = now + 2 if @message
    end

    def slide
      @deck[@index]
    end

    def open_session
      session = Session.new(@deck.path)
      session.write(index: @index, step: @step, started_at: @started_at)
      session
    rescue Error
      nil
    end

    def publish
      @session&.write(index: @index, step: @step, started_at: @started_at)
    end

    # -- drawing

    def build_layout
      @layout = Layout.new(fonts: @options.fonts, caps: @caps)
      @pages = {}
    end

    def page
      key = [@index, @step, @screen.cols, slide_rows]
      @pages.shift if @pages.size > 50
      @pages[key] ||= @layout.render(slide, @screen.cols, slide_rows, step: @step)
    end

    def slide_rows
      [@screen.rows - 1, 1].max
    end

    def paint
      @screen.clear
      unless @blank
        page.drop(@scroll).first(slide_rows).each_with_index { |line, y| @screen.put(0, y, line) }
        status if @bar || @message || !@number.empty?
      end
      yield if block_given?
      @terminal.write(@screen.flush)
    end

    def status
      y = @screen.rows - 1
      @message = nil if @message && now > @message_until
      left = @message || (@number.empty? ? @deck.title : "go to #{@number}")
      left = "" unless @message || @caps.printable?(left)
      place = "#{@index + 1}/#{@deck.size}"
      place = "#{more} #{place}" if page.size - @scroll > slide_rows
      right = " #{place}  #{clock} "
      style = late? ? :error : :dim
      room = @screen.cols - Text.width(right)
      @screen.fill(0, y, @screen.cols, 1)
      if room >= 0
        @screen.put(room, y, [[right, style]])
        gauge = room >= 50 ? progress(16) : []
        @screen.put(room - 16, y, gauge)
        room -= 17 unless gauge.empty?
      end
      left = Text.truncate(left, [room - 1, 0].max, ellipsis: @caps.utf8? ? "…" : "~")
      @screen.put(1, y, [[left, @message ? :strong : :dim]])
    end

    def progress(width)
      done = @deck.size > 1 ? (@index * width).fdiv(@deck.size - 1).round : width
      filled, empty = @caps.utf8? ? %w[━ ─] : %w[= -]
      [[filled * done, :bullet], [empty * (width - done), :border]]
    end

    def more
      @caps.utf8? ? "↓" : "v"
    end

    def clock
      passed = (Time.now - @started_at).to_i
      total = @options.duration
      total ? "#{minutes(passed)}/#{minutes(total)}" : minutes(passed)
    end

    def late?
      @options.duration && Time.now - @started_at > @options.duration
    end

    def minutes(seconds)
      hours, rest = seconds.divmod(3600)
      hours.positive? ? format("%d:%02d:%02d", hours, *rest.divmod(60)) : format("%02d:%02d", *rest.divmod(60))
    end

    def say(message)
      @message = Text.clean(message).tr("\n", " ")
      @message_until = now + MESSAGE_TIME
    end

    # -- small commands

    def unblank
      @blank = false
    end

    def change_mode
      modes = Capabilities::MODES
      if @caps.utf8?
        mode = modes[(modes.index(@caps.mode) + 1) % modes.size]
        mode = :auto if mode == :ascii # that one is for terminals without UTF-8
        @caps = @caps.with(mode: mode)
        build_layout
        say("letters: #{mode}")
      else
        say("this terminal has no UTF-8; only ascii will do")
      end
    end

    def toggle_bar
      @bar = !@bar
    end

    def restart_clock
      @started_at = Time.now
      publish
      say("clock restarted")
    end

    def suspend
      @terminal.suspend
      resized
    end

    def resized
      @screen.resize(*@terminal.size)
      @scroll = 0
      return if @terminal.cell == @caps.cell

      @caps = @caps.with(cell: @terminal.cell)
      build_layout
    end

    # -- input

    # Waits for a key. Resizing and file watching are dealt with here, so they
    # work in every window. Returns nil on a tick.
    def wait(others = [])
      key = @terminal.read(TICK, others)
      watch
      return key unless key == :resize

      resized
      nil
    end

    # Reads a line at the bottom of the screen; nil if cancelled.
    def ask(label)
      text = +""
      loop do
        paint { draw_prompt(label, text) }
        key = wait
        case key
        when :enter then return text
        when :escape, :interrupt, :hangup then return
        when :backspace
          return if text.empty?

          text = text.each_grapheme_cluster.to_a[0...-1].join
        when :clear_line then text = +""
        when String then text << key
        end
      end
    end

    def draw_prompt(label, text)
      y = @screen.rows - 1
      room = [@screen.cols - label.size - 3, 1].max
      visible = text.each_grapheme_cluster.to_a
      visible.shift while Text.width(visible.join) > room
      @screen.fill(0, y, @screen.cols, 1)
      @screen.put(0, y, [[" #{label}", :heading], [visible.join, :text], [" ", :select]])
    end

    # -- windows

    def overview
      selected = @index
      loop do
        paint { draw_overview(selected) }
        case wait
        when "j", "n", :down, :right then selected += 1
        when "k", "p", :up, :left then selected -= 1
        when :page_down, " " then selected += 10
        when :page_up then selected -= 10
        when "g", :home then selected = 0
        when "G", :end then selected = @deck.size - 1
        when :enter then return go(selected)
        when "o", "q", :escape, :interrupt, :hangup then return
        end
        selected = selected.clamp(0, @deck.size - 1)
      end
    end

    def draw_overview(selected)
      lines = @deck.slides.each_with_index.map do |slide, i|
        [[format("%3d  %s", i + 1, slide.title), i == selected ? :select : :text]]
      end
      room = [@screen.rows - 6, 1].max
      draw_window(@deck.title, lines, (selected - (room / 2)).clamp(0, [lines.size - room, 0].max))
    end

    def help_lines
      width = KEYS.map { |keys, _| Text.width(keys) }.max
      KEYS.map { |keys, action| [[keys + (" " * (width - Text.width(keys) + 3)), :strong], [action, :text]] }
    end

    # Shows lines until dismissed.
    def window(title, lines, footer: nil)
      offset = 0
      loop do
        paint { draw_window(title, lines, offset, footer: footer) }
        key = wait
        return key if %i[enter escape interrupt hangup].include?(key) || %w[q ?].include?(key)

        offset = scroll_window(key, offset, lines.size)
      end
    end

    def scroll_window(key, offset, size)
      room = window_rows
      offset += { "j" => 1, down: 1, "k" => -1, up: -1, " " => room, page_down: room, page_up: -room,
                  "g" => -size, home: -size, "G" => size, end: size }.fetch(key, 0)
      offset.clamp(0, [size - room, 0].max)
    end

    def window_rows
      [@screen.rows - 6, 1].max
    end

    def draw_window(title, lines, offset, footer: nil)
      room = [@screen.cols - 8, 1].max
      visible = lines.drop(offset).first(window_rows)
      footer = [footer, "#{offset + visible.size}/#{lines.size}"].compact.join("   ") if lines.size > visible.size
      width = [*lines.map { |line| line.sum { |text, _| Text.width(text) } },
               Text.width(title) + 2, Text.width(footer.to_s) + 2, 20].max.clamp(1, room)
      left = (@screen.cols - width - 4) / 2
      @screen.hide_images
      top = [(@screen.rows - visible.size - 2) / 2, 0].max
      corner = Layout::FRAMES[@caps.utf8?]
      @screen.fill(left, top, width + 4, visible.size + 2)
      draw_edge(left, top, width, title, corner[0], corner[1], corner[2], :heading)
      visible.each_with_index do |line, i|
        @screen.put(left, top + 1 + i, [["#{corner[3]} ", :border], *clip(line, width)])
        @screen.put(left + width + 2, top + 1 + i, [[" #{corner[3]}", :border]])
      end
      draw_edge(left, top + visible.size + 1, width, footer.to_s, corner[4], corner[1], corner[5], :dim)
    end

    def draw_edge(left, y, width, label, first, bar, last, style)
      @screen.put(left, y, [["#{first}#{bar * (width + 2)}#{last}", :border]])
      @screen.put(left + 2, y, [[" #{Text.truncate(label, width - 2, ellipsis: "")} ", style]]) unless label.empty?
    end

    def clip(line, width)
      line.filter_map do |text, style|
        next if width <= 0

        text = Text.truncate(text, width, ellipsis: "") if Text.width(text) > width
        width -= Text.width(text)
        [text, style]
      end
    end

    # -- commands

    def run_script
      script = slide.script or return say("no shell script on this slide")
      lines = script.lines(chomp: true).map { |line| Text.segments(Highlighter.atoms(line, "sh")) }
      key = window("Run this?", lines, footer: "enter: run   esc: cancel")
      run_in_window(script) if key == :enter
    end

    def run_in_window(command)
      return if command.to_s.strip.empty?

      running = ShellCommand.new(command)
      offset = 0
      follow = true
      loop do
        # Take in all there is, but let the screen breathe between big bursts.
        20.times { break unless running.pump }
        lines = running.lines.map { |line| [[line, :text]] }
        offset = [lines.size - window_rows, 0].max if follow
        paint { draw_window(command.lines.first.chomp, lines, offset, footer: verdict(running)) }
        key = wait(running.running? ? [running.output] : [])
        break if %i[enter escape interrupt hangup].include?(key) || key == "q"
        next unless key

        follow = false
        offset = scroll_window(key, offset, lines.size)
      end
    ensure
      running&.stop
    end

    def verdict(command)
      return "running   esc: stop" if command.running?
      return "done" if command.status.success?

      command.status.signaled? ? "killed by signal #{command.status.termsig}" : "exit status #{command.status.exitstatus}"
    end

    # For demos that need the terminal to themselves: an editor, top, ssh...
    def run_on_terminal(command)
      return if command.to_s.strip.empty?

      @terminal.lend do
        # Ctrl-C is meant for the command, not for the talk.
        old = trap("INT") { nil }
        system("/bin/sh", "-c", command)
        trap("INT", old || "DEFAULT")
        $stdout.write("\n[press enter to return to the slides] ")
        $stdout.flush
        $stdin.gets
      end
      resized
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
