# frozen_string_literal: true

module Dot
  module Agent
    class AgentHomes
      # The folders between the home directory and something in an agent's
      # folder. One that is a symbolic link means the thing is somewhere else,
      # often in somebody's dotfiles.
      module Way
        module_function

        # @param path [String] absolute
        # @param root [String] the agent's folder
        # @param home [String] the home directory
        # @return [String, nil] the first link on the way to path, path included: below the home directory,
        #   or from the agent's folder down when that is outside it
        def link(path, root:, home:)
          top = path.start_with?("#{home}/") ? home : File.dirname(root)
          steps = path.delete_prefix("#{top}/").split("/")
          steps.each_index.map { File.join(top, *steps[0..it]) }.find { File.symlink?(it) }
        end
      end
    end
  end
end
