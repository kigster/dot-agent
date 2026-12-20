# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # git, run as the user through {Command}.
      class Git
        # @param command [Command]
        def initialize(command: Command.new)
          @command = command
        end

        # @overload call(*arguments)
        #   @param arguments [Array<String>] everything after `git`
        # @return [Result]
        # @raise [ConfigError] when git is not installed
        def call(*)
          command.call("git", *)
        rescue Missing
          raise ConfigError, "git is not on PATH; publishing a profile needs git"
        end

        private

        # @return [Command]
        attr_reader :command
      end
    end
  end
end
