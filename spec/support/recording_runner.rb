# frozen_string_literal: true

# Stands in for `Sources::Runner`: records each command, and reads the file it
# was given while it still exists, so no spec opens a viewer or a pager.
class RecordingRunner
  # @return [Array<Array<String>>] the argument lists, in order
  attr_reader :commands

  # @return [Array<String>] what the last argument's file held when each command ran
  attr_reader :contents

  # @param succeed [Boolean] what every command answers
  # @param during [Proc, nil] called while a command "runs"
  def initialize(succeed: true, during: nil)
    @succeed = succeed
    @during = during
    @commands = []
    @contents = []
  end

  # @param argv [Array<String>]
  # @return [Boolean]
  def run(*argv)
    commands << argv
    contents << File.binread(argv.last)
    @during&.call
    @succeed
  end
end
