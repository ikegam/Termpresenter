# frozen_string_literal: true

module Termpresenter
  # The speaker's view: follows a talk running in another terminal and shows the
  # notes, what comes next, and the time.
  class NotesApp
    TICK = 0.2

    def initialize(path, deck, terminal, options)
      @path = path
      @deck = deck
      @terminal = terminal
      @options = options
      @session = Session.new(deck.path)
      @screen = Term::Screen.new(*terminal.size, options.theme, utf8: options.caps.utf8?)
    end

    def run
      loop do
        paint(@session.read)
        case @terminal.read(TICK)
        when "q", :interrupt, :eof, :hangup then break
        when :suspend
          @terminal.suspend
          @screen.resize(*@terminal.size)
        when :resize then @screen.resize(*@terminal.size)
        end
        refresh
      end
    end

    private

    def refresh
      @deck = Deck.new(@path) if @deck.stale?
    rescue Error
      nil # half-saved; the old notes will do until the next look
    end

    def paint(state)
      @screen.clear
      lines = state ? notes(state) : waiting
      lines.first(@screen.rows).each_with_index { |line, y| @screen.put(1, y, line) }
      @terminal.write(@screen.flush)
    end

    def waiting
      [[], [["Waiting for the presentation to start:", :text]], [], [["  tmptr #{@path}", :code]], [], [["q: quit", :dim]]]
    end

    def notes(state)
      index = state.index.clamp(0, @deck.size - 1)
      slide = @deck[index]
      following = @deck[index + 1]
      passed = (Time.now.to_f - state.started_at).to_i
      left = @options.duration && (@options.duration - passed)
      time = format("%02d:%02d", *passed.divmod(60))
      time += format("   %s%02d:%02d left", left.negative? ? "-" : "", *left.abs.divmod(60)) if left
      steps = slide.steps.positive? ? "   step #{state.step}/#{slide.steps}" : ""
      width = [@screen.cols - 2, 1].max
      body = slide.notes.empty? ? "(no notes)" : slide.notes
      [
        [["#{index + 1}/#{@deck.size}", :strong], ["#{steps}   ", :dim], [time, left&.negative? ? :error : :text]],
        [], [[slide.title, :heading]], [],
        *Text.wrap(Text.atoms(body, slide.notes.empty? ? :dim : :text), width).first.map { |line| Text.segments(line) },
        [], [["next: ", :dim], [following ? following.title : "the end", :text]]
      ]
    end
  end
end
