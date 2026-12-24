# frozen_string_literal: true

require "test_helper"
require "open3"

class DeckTest < Minitest::Test
  include Helpers

  ROOT = File.expand_path("..", __dir__)

  def test_directory
    Dir.mktmpdir do |dir|
      File.write("#{dir}/02.txt", "二")
      File.write("#{dir}/01.md", "---\ntitle: T\n---\n# a\n---\n# b")
      File.write("#{dir}/README", "ignored")
      deck = Deck.new(dir)
      assert_equal %w[a b 二], deck.slides.map(&:title)
      assert_equal "T", deck.title
      refute deck.stale?
      File.write("#{dir}/03.txt", "三")
      assert deck.stale?
    end
  end

  def test_no_slides
    Dir.mktmpdir { |dir| assert_raises(Error) { Deck.new(dir) } }
    assert_raises(Error) { Deck.new("/nonexistent") }
  end

  def test_sample_presentation
    deck = Deck.new("#{ROOT}/presen.md")
    assert_operator deck.size, :>, 5
    figures = deck.slides.flat_map(&:all_blocks).grep(Block::Figure)
    refute_empty figures
    figures.each { |figure| assert Image.load(figure.path) }
  end

  def test_command
    out, status = Open3.capture2e(RbConfig.ruby, "#{ROOT}/bin/tmptr", "--list", chdir: ROOT)
    assert status.success?, out
    assert_includes out, "TermPresenter"
    out, status = Open3.capture2e(RbConfig.ruby, "#{ROOT}/bin/tmptr", "nope.md")
    assert_equal ["tmptr: no such file or directory: nope.md\n", 1], [out, status.exitstatus]
  end

  def test_shell_command
    command = ShellCommand.new("echo 日本; exit 3")
    while command.running?
      IO.select([command.output], nil, nil, 1)
      command.pump
    end
    assert_equal ["日本"], command.lines
    assert_equal 3, command.status.exitstatus
  end

  def test_shell_command_stops
    command = ShellCommand.new("sleep 60")
    command.stop
    refute command.running?
  end
end
