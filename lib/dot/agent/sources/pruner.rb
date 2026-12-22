# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Sources
      # Takes back the links a run no longer makes.
      #
      # A filter that only ever adds is not a filter: tighten `exclude_skills`
      # and the skill you just excluded would sit in skills/ forever, still
      # linked, still loaded, with nothing left to say why. The same goes for a
      # skill an upstream repository has since deleted or renamed.
      #
      # Only owners this run actually enumerated are pruned, and only paths the
      # previous manifest claimed, so a source whose clone failed on a network
      # blip keeps its skills instead of losing them. Nor is anything the
      # configuration still asks for, even when this run could not place it:
      # a run that mistakes its own work for somebody else's refuses all of it,
      # and must not then remove it as well.
      class Pruner
        # @param linker [Linker] what this run installed, and the manifest it writes
        # @param reporter [Reporter]
        # @param labels [Labels]
        # @param plugins [String] the plugins/ directory
        # @param dry_run [Boolean]
        def initialize(linker:, reporter:, labels:, plugins:, dry_run:)
          @linker = linker
          @reporter = reporter
          @labels = labels
          @plugins = plugins
          @dry_run = dry_run
        end

        # @param previous [Hash{String => String}] dest => owner, as of the last run
        # @param reconciled [Array<String>] owners this run enumerated in full
        # @return [void]
        def prune(previous, reconciled)
          stale = previous.select do |dest, owner|
            reconciled.include?(owner) && !linker.wanted?(dest)
          end
          return if stale.empty?

          reporter.say
          reporter.say(reporter.paint("no longer installed", 1))
          stale.each { |dest, owner| drop(dest, owner) }
        end

        # Names what is in dirs and nobody accounts for: dropped sources of a
        # run that lost its record, or something put there by hand. It is
        # copied to ~/.agents with the rest, so it should not go unsaid.
        #
        # @param dirs [Array<String>] skills/ and plugins/
        # @return [void]
        def mention_strays(dirs)
          found = dirs.select { File.directory?(it) }.flat_map { |dir| Dir.children(dir).sort.reject { it.start_with?(".") }.map { File.join(dir, it) } }
          found.reject { linker.manifest.owner(it) || linker.wanted?(it) }.each do |path|
            reporter.warn("#{labels.short(path)} comes from no source, and dota has no record of making it; left alone. Delete #{path} if you do not want it")
          end
        end

        private

        # @return [Linker]
        attr_reader :linker

        # @return [Reporter]
        attr_reader :reporter

        # @return [Labels]
        attr_reader :labels

        # @return [String]
        attr_reader :plugins

        # @return [Boolean]
        attr_reader :dry_run

        # @param dest [String]
        # @param owner [String]
        # @return [void]
        def drop(dest, owner)
          short = labels.short(dest)
          if !File.exist?(dest) && !File.symlink?(dest)
            reporter.note("#{short}: already gone")
          elsif !linker.manifest.unchanged?(dest)
            reporter.warn("#{short} is no longer installed by #{owner} but has changed, left alone")
          elsif File.symlink?(dest)
            reporter.note("#{short}: dropped by #{owner}")
            FileUtils.rm_f(dest) unless dry_run
          elsif File.directory?(dest) && File.dirname(dest) == plugins
            # A bundle is a copy rather than a link, and plugins/ is
            # regenerable in full from the configuration, so a copy this
            # installer made and no longer makes is removed rather than left to
            # sit there unexplained.
            reporter.note("#{short}: dropped by #{owner}")
            erase(dest) unless dry_run
          elsif File.exist?(dest)
            reporter.warn("#{short} is no longer installed by #{owner} but is not a symlink; left alone")
          end
          linker.manifest.forget(dest) unless dry_run
        end

        # Renamed before it is deleted, so that a run killed in the middle
        # leaves nothing that passes for a copy somebody edited.
        #
        # @param dest [String]
        # @return [void]
        def erase(dest)
          doomed = SafePath.scratch_beside(dest)
          File.rename(dest, doomed)
          FileUtils.rm_rf(doomed)
        end
      end
    end
  end
end
