# frozen_string_literal: true

require "io/console"
require "pty"
require "rbconfig"
require "timeout"

# The real `dota` on a pseudo-terminal, for what a fake stream cannot show:
# what each key does while a question waits. Always `close` it.
class TerminalSession
  # @return [String] the executable of this checkout
  EXE = File.expand_path("../../exe/dota", __dir__)

  # @return [Numeric] seconds before a step counts as stuck; one that is done ends its wait at once
  PATIENCE = 120

  # @param environment [Hash{String => String}]
  # @param arguments [Array<String>] what follows `dota`
  def initialize(environment, *)
    @seen = +""
    @output, @keyboard, @pid = PTY.spawn(environment.merge("NO_COLOR" => "1", "TERM" => "xterm"), RbConfig.ruby, EXE, *)
  end

  # @return [String] everything the terminal has shown
  attr_reader :seen

  # @return [Process::Status, nil] nil while it runs
  attr_reader :status

  # @param pattern [Regexp]
  # @return [self] once the terminal has shown it
  def wait_for(pattern)
    Timeout.timeout(PATIENCE, Timeout::Error, "never saw #{pattern.inspect} in:\n#{seen}") { read until seen.match?(pattern) }
    self
  end

  # The program is reading again before each next key.
  #
  # @param keys [Array<String>]
  # @return [self]
  def press(*keys)
    keys.each do |key|
      keyboard.write(key)
      settle
    end
    self
  end

  # Keys that answer nothing, close together: when one of them is no longer
  # ignored, what dota does then shows after the last.
  #
  # @param keys [Array<String>]
  # @return [self]
  def press_quickly(*keys)
    keys.each do |key|
      keyboard.write(key)
      sleep 0.02
    end
    settle
    self
  end

  # Closes the terminal's other end, as closing its window does.
  #
  # @return [self]
  def hang_up
    [keyboard, output].each { it.close unless it.closed? }
    self
  end

  # @return [Process::Status] once the program has ended
  def finish
    Timeout.timeout(PATIENCE, Timeout::Error, "still running, after:\n#{seen}") do
      read while running?
      nil while read
    end
    status
  end

  # @return [Boolean]
  def running? = (@status ||= Process.wait2(pid, Process::WNOHANG)&.last).nil?

  # The terminal goes first: a killed program does not finish exiting while
  # its terminal holds output nobody reads.
  #
  # @return [void]
  def close
    hang_up
    return unless running?

    Process.kill("KILL", pid)
    Process.wait(pid)
  end

  private

  # @return [IO]
  attr_reader :output

  # @return [IO]
  attr_reader :keyboard

  # @return [Integer]
  attr_reader :pid

  # Reads what is there, waiting a moment for it.
  #
  # @return [Boolean] whether there was anything
  def read
    return sleep(0.05) && false if output.closed?
    return false unless output.wait_readable(0.05)

    seen << output.read_nonblock(65_536).force_encoding(Encoding::UTF_8).scrub
    true
  rescue EOFError, Errno::EIO
    sleep(0.05) && false
  end

  # Waits until the program has dealt with a key. It turns the echo off for
  # as long as it reads one, so the echo tells when it reads the next.
  #
  # @return [void]
  def settle
    sleep 0.04
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 2
    read until reading? || !running? || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    nil while read
  end

  # @return [Boolean]
  def reading?
    !output.echo?
  rescue IOError, SystemCallError
    true
  end
end
