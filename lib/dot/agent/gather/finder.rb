# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # Looks in every agent's folders for what people put there, resolves the
      # links, and drops what is not for gathering.
      class Finder
        # @param paths [Paths]
        # @param runner [Sources::Runner]
        # @raise [ConfigError] when the install record is not one dota wrote
        def initialize(paths:, runner:)
          @paths = paths
          @homes = AgentHomes.new(paths)
          @record = InstallRecord.load(paths)
          @vendor = Vendor.new(paths:, runner:)
          @installed = []
          @refused = {}
          @passed_over = {}
        end

        # @param excluded [Array<String>] absolute directories to leave out
        # @return [Findings]
        def call(excluded: [])
          unreadable(excluded).each { refused[it] = "this folder cannot be read" }
          kept = Sighting.all(homes).reject { |sighting| excluded.any? { sighting.under?(it) } }
          candidates = kept.group_by { [it.kind, it.real] }.values.filter_map { candidate(it) }
          Findings.new(candidates: outside_plugins(candidates), installed: installed.uniq, refused:, passed_over:)
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [AgentHomes]
        attr_reader :homes

        # @return [InstallRecord]
        attr_reader :record

        # @return [Vendor]
        attr_reader :vendor

        # @return [Array<String>]
        attr_reader :installed

        # @return [Hash{String => String}]
        attr_reader :refused

        # @return [Hash{String => String}]
        attr_reader :passed_over

        # @param excluded [Array<String>]
        # @return [Array<String>] folders that nobody can say the content of
        def unreadable(excluded)
          homes.all.flat_map(&:places).flat_map(&:unreadable).uniq.reject do |path|
            excluded.any? { |directory| [path, File.realpath(path)].any? { "#{it}/".start_with?("#{directory}/") } }
          end
        end

        # @param group [Array<Sighting>] every path to one real folder
        # @return [Candidate, nil]
        def candidate(group)
          best = group.find(&:original?) || group.first
          described(best, group) unless left_out?(best, group)
        rescue SystemCallError => e
          refused[best.path] = "it cannot be read: #{Sources::Labels.printable(e.message)}"
          nil
        end

        # @param best [Sighting]
        # @param group [Array<Sighting>]
        # @return [Candidate]
        # @raise [SystemCallError] when a file in it cannot be read
        def described(best, group)
          metadata = Metadata.read(best.real)
          name = File.basename(best.path)
          Candidate.new(name:, kind: best.kind, seen: [best.path, *group.map(&:path)].uniq, real: best.real, metadata:,
                        vendor: vendor.call(name:, sighting: best, metadata:), sha256: SafePath.content_fingerprint(best.real))
        end

        # @param best [Sighting]
        # @param group [Array<Sighting>]
        # @return [Boolean] whether it is not to be gathered; the reason is noted
        def left_out?(best, group)
          if installed_by_dota?(best, group)
            installed << File.basename(best.path)
            return true
          end

          if (reason = not_for_gathering(best))
            passed_over[best.path] = reason
          elsif (reason = problem_with(best))
            refused[best.path] = reason
          end
          !reason.nil?
        end

        # Only where the files are counts. `install` links every skill in
        # ~/.agents for Claude, so a link of dota's may lead to somebody's own.
        #
        # @param best [Sighting]
        # @param group [Array<Sighting>]
        # @return [Boolean]
        def installed_by_dota?(best, group)
          [best.real, *group.map(&:path).reject { File.symlink?(it) }].any? { record.installed?(it) }
        end

        # @param best [Sighting]
        # @return [String, nil]
        def not_for_gathering(best)
          return "it belongs to an agent or to a marketplace plugin" if homes.agents_own?(best.real)
          return "it is in your profile" if best.under?(paths.profile)
          return "dota assembled it" if [paths.work, paths.resources].any? { File.exist?(it) && best.under?(File.realpath(it)) }

          "it is a plugin for one agent only, which dota does not install" if best.place.shape == AgentHomes::Shape::SCRIPT
        end

        # @param best [Sighting]
        # @return [String, nil] why it cannot be copied into a git repository and installed from there
        def problem_with(best)
          return "its name cannot be used in a path" unless best.path.valid_encoding? && SafePath.name?(File.basename(best.path))
          return "your home, an agent's folder or dota's own is in it" if homes.holds_a_home?(best.real)

          SafePath.tree!(best.real)
          nil
        rescue ConfigError => e
          e.message
        end

        # A skill reached through a link into a plugin comes with the plugin.
        #
        # @param candidates [Array<Candidate>]
        # @return [Array<Candidate>]
        def outside_plugins(candidates)
          plugins = candidates.select { it.kind == :plugins }.map(&:real)
          candidates.reject do |candidate|
            inside = plugins.any? { candidate.real.start_with?("#{it}/") }
            passed_over[candidate.path] = "it is part of a plugin" if inside
            inside
          end
        end
      end
    end
  end
end
