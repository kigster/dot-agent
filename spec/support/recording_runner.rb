# frozen_string_literal: true

# Stands in for `Configure.attend`: records each command, and reads the file it
# was given while it still exists, so no spec opens a viewer or a pager.
class RecordingRunner
  # @return [Array<Array<String>>] the argument lists, in order
  attr_reader :commands

  # @return [Array<String>] what the last argument's file held when each command ran
  attr_reader :contents

  # @return [Array<String>] what each command was told to say if it fails
  attr_reader :consequences

  # @param error [Exception, nil] raised by every command
  def initialize(error: nil)
    @error = error
    @commands = []
    @contents = []
    @consequences = []
  end

  # @param argv [Array<String>]
  # @param consequence [String]
  # @return [void]
  def call(argv, consequence:)
    commands << argv
    contents << File.binread(argv.last)
    consequences << consequence
    raise @error if @error
  end
end
