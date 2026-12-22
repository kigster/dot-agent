# frozen_string_literal: true

module Dot
  module Agent
    class Linker
      # Everything one linking run's steps share: where things are, where to
      # report, what has been counted, the two switches, and the selection.
      #
      # @!attribute [r] paths
      #   @return [Paths]
      # @!attribute [r] reporter
      #   @return [Reporter]
      # @!attribute [r] tally
      #   @return [Tally]
      # @!attribute [r] dry_run
      #   @return [Boolean] report what would happen, touch nothing
      # @!attribute [r] overwrite
      #   @return [Boolean] repoint symlinks that point somewhere else
      # @!attribute [r] selection
      #   @return [Selection] which parts the run links: :agents_md is the
      #     instruction links, anything else the shared folders
      # @!attribute [r] record
      #   @return [InstallRecord] what dota installed; every link made or found right is added
      Context = Data.define(:paths, :reporter, :tally, :dry_run, :overwrite, :selection, :record) do
        # @return [String] ~/.agents with every symlink on the way resolved.
        #   ~/.agents may itself be a link to a checkout, in which case
        #   ../../.agents/skills/foo and ../../github/you/repo/skills/foo name
        #   the same directory, and only the physical path says so.
        def agents_real = File.realpath(paths.agents)
      end
    end
  end
end
