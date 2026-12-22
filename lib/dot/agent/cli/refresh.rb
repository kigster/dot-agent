# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # Brings an installed environment up to date: moves every source to its newest commit, copies
      # the skills and plugins that changed over the ones in ~/.agents, and
      # relinks. Runs no installer, so nothing new lands on PATH.
      class Refresh < Command
        desc "Move every source to its newest commit, update skills and plugins in ~/.agents, and relink; runs no installers"

        option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Say what would happen, change nothing"

        # @param dry_run [Boolean]
        # @return [void]
        # @raise [Sources::Incomplete] at the end, when a source failed
        def call(dry_run:, profile: nil, **)
          paths = paths(profile:)
          manifest = FileManifest.load(paths)
          sources = Sources.new(paths:, reporter:)
          assembly = sources.refresh(dry_run:)

          # The copy step updates every item it copied and nobody edited since,
          # so a pulled skill reaches ~/.agents; anything else there stays.
          sources.complete!("refresh") do
            listing = manifest.listing(assembly:, reporter:, dry_run:)
            Copier.new(paths:, reporter:, dry_run:, update: true, selection: Selection.only(:skills, :plugins), held: sources.held, listing:).call
            Linker.new(paths:, reporter:, dry_run:, selection: link_selection(paths)).call
          end
        end

        private

        # Refresh copies skills and plugins only, so ~/.agents/AGENTS.md exists
        # only after an install. Until then it still links the skills and
        # plugins it just copied, and says which command makes the instruction
        # links.
        #
        # @param paths [Paths]
        # @return [Selection]
        def link_selection(paths)
          return Selection.everything if File.file?(paths.agents_md)

          reporter.warn("no #{paths.agents_md} yet: run `dota install --agents-md` to make the instruction links")
          Selection.except(:agents_md)
        end
      end
    end
  end
end
