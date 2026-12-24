# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"

module Termpresenter
  # Tells other processes of the same user where the talk is, so that
  # `tmptr --notes` in a second terminal can follow along.
  class Session
    State = Struct.new(:index, :step, :started_at, :pid)

    def initialize(deck_path)
      @file = File.join(directory, "#{Digest::SHA256.hexdigest(File.realpath(deck_path))[0, 24]}.json")
    end

    def write(index:, step:, started_at:)
      temporary = "#{@file}.#{Process.pid}"
      File.write(temporary, JSON.generate(index: index, step: step, started_at: started_at.to_f, pid: Process.pid))
      File.rename(temporary, @file)
    rescue SystemCallError
      nil # notes are a convenience; the talk goes on
    end

    # The state of the running talk, or nil when there is none.
    def read
      data = JSON.parse(File.read(@file))
      Process.kill(0, data["pid"])
      State.new(*data.values_at("index", "step", "started_at", "pid"))
    rescue SystemCallError, JSON::ParserError, TypeError
      nil
    end

    def close
      state = read
      File.delete(@file) if state&.pid == Process.pid
    rescue SystemCallError
      nil
    end

    private

    def directory
      base = ENV["XDG_RUNTIME_DIR"].to_s
      base = Dir.tmpdir if base.empty? || !File.directory?(base)
      dir = File.join(base, "tmptr-#{Process.uid}")
      FileUtils.mkdir_p(dir, mode: 0o700)
      stat = File.lstat(dir)
      raise Error, "#{dir} is not ours" unless stat.directory? && stat.owned? && stat.mode.nobits?(0o022)

      dir
    rescue SystemCallError => e
      raise Error, "cannot create a session directory: #{e.message}"
    end
  end
end
