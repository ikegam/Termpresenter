# frozen_string_literal: true

module Termpresenter
  # A shell command whose output is collected while it runs.
  class ShellCommand
    LIMIT = 200_000 # bytes kept, the latest ones

    attr_reader :output, :status

    def initialize(command)
      @output = IO.pipe.then do |reader, writer|
        # A group of its own, so that everything it starts can be stopped.
        @pid = Process.spawn("/bin/sh", "-c", command, in: File::NULL, out: writer, err: writer, pgroup: true)
        writer.close
        reader
      end
      @bytes = +"".b
    end

    def running?
      @status.nil?
    end

    # Takes in what has arrived. Returns true if anything changed.
    def pump
      return false unless running?

      chunk = @output.read_nonblock(65_536, exception: false)
      return reap if chunk == :wait_readable
      return finish if chunk.nil?

      @bytes << chunk
      @bytes = @bytes.byteslice(-LIMIT, LIMIT) if @bytes.bytesize > LIMIT
      @lines = nil
      true
    end

    def lines
      @lines ||= Text.clean(@bytes.dup.force_encoding("UTF-8")).split("\n")
    end

    def stop
      return unless running?

      signal("TERM")
      20.times do
        return finish if Process.wait(@pid, Process::WNOHANG)&.then { @status = $? }

        sleep 0.01
      end
      signal("KILL")
      finish
    end

    private

    def signal(name)
      Process.kill(name, -@pid)
    rescue Errno::ESRCH, Errno::EPERM
      nil
    end

    # The shell may be gone while a background job still holds the pipe.
    def reap
      return false unless Process.wait(@pid, Process::WNOHANG)

      @status = $?
      @output.close
      true
    end

    def finish
      unless @status
        Process.wait(@pid)
        @status = $?
      end
      @output.close unless @output.closed?
      true
    end
  end
end
