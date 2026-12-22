# frozen_string_literal: true

require "json"

module Dot
  module Agent
    class Gather
      # Who a skill or plugin comes from, as far as that can be read: the owner
      # of the git repository it is a checkout of, the owner in the lock file of
      # `npx skills`, or what its manifest says. Failing all of those, the
      # agent's folder it was found in.
      class Vendor
        # What was found.
        #
        # @!attribute [r] name
        #   @return [String] safe as a folder's name and in a source's name
        # @!attribute [r] known
        #   @return [Boolean] false when it is only the agent's folder
        Answer = Data.define(:name, :known)

        # A remote's address with a host: `https://host/owner/repo`, `git@host:owner/repo`.
        #
        # @return [Regexp]
        REMOTE = %r{\A(?:(?:https?|ssh|git)://(?:[^@/]+@)?[^/]+/|(?:[^@/:]+@)?[\w-]+(?:\.[\w-]+)+:)(?<path>[^?#]+)}

        # @return [String] the lock file `npx skills add --global` keeps in ~/.agents
        LOCK = ".skill-lock.json"

        # @param paths [Paths]
        # @param runner [Sources::Runner]
        def initialize(paths:, runner:)
          @paths = paths
          @runner = runner
          @remotes = {}
        end

        # @param name [String]
        # @param sighting [Sighting]
        # @param metadata [Metadata]
        # @return [Answer]
        def call(name:, sighting:, metadata:)
          found = remote_owner(sighting) || (locked_owner(name) if in_agents?(sighting)) || owner(metadata.repository) || metadata.author
          slug = slug(found)
          slug ? Answer.new(name: slug, known: true) : Answer.new(name: slug(sighting.folder), known: false)
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Sources::Runner]
        attr_reader :runner

        # @return [Hash{String => String, nil}] by repository
        attr_reader :remotes

        # @param text [String, nil]
        # @return [String, nil] lower case letters, digits, `.`, `_` and `-`; nil when nothing is left
        def slug(text)
          cleaned = text.to_s.downcase.gsub(/[^a-z0-9._-]+/, "-").gsub(/\A[^a-z0-9]+|[^a-z0-9]+\z/, "")[0, 60]
          cleaned unless cleaned.empty?
        end

        # @param address [String, nil]
        # @return [String, nil] `owner` of `https://github.com/owner/repo.git`
        def owner(address)
          path = address.to_s.strip.match(REMOTE)&.[](:path)
          parts = path.to_s.split("/").reject(&:empty?)
          parts[-2] if parts.size >= 2
        end

        # @param sighting [Sighting]
        # @return [String, nil]
        def remote_owner(sighting)
          top = repository(sighting)
          top && remotes.fetch(top) { remotes[top] = owner(remote(top)) }
        end

        # The checkout a skill is in. A repository that holds the agent's
        # folder, or the home directory, is somebody's dotfiles and says
        # nothing about the skill.
        #
        # @param sighting [Sighting]
        # @return [String, nil]
        def repository(sighting)
          holders = [paths.home, sighting.place.directory].select { File.exist?(it) }.map { "#{File.realpath(it)}/" }
          Enumerator.produce(sighting.real) { File.dirname(it) }
                    .take_while { |folder| folder != "/" && holders.none? { it.start_with?("#{folder}/") } }
                    .find { File.exist?(File.join(it, ".git")) }
        end

        # git may answer for another repository than the one asked about, so its answer is checked first.
        #
        # @param top [String]
        # @return [String, nil] the address of `origin`
        def remote(top)
          found = git(top, "rev-parse", "--show-toplevel")
          git(top, "config", "--local", "--get", "remote.origin.url") if found && File.identical?(found, top)
        end

        # @overload git(top, *arguments)
        #   @param top [String]
        #   @param arguments [Array<String>]
        # @return [String, nil] what git printed; nil when it failed or is not installed
        def git(top, *)
          out, _err, status = runner.capture("git", "-C", top, *)
          out.chomp if status.success?
        rescue Errno::ENOENT
          nil
        end

        # @param sighting [Sighting]
        # @return [Boolean] whether it is in ~/.agents, all the lock file speaks of
        def in_agents?(sighting) = File.exist?(paths.agents) && sighting.real.start_with?("#{File.realpath(paths.agents)}/")

        # @param name [String]
        # @return [String, nil] `owner` of the lock's `owner/repo`
        def locked_owner(name)
          entry = lock[name]
          source = entry["source"] if entry.is_a?(Hash)
          source[%r{\A([\w.-]+)/[\w.-]+\z}, 1] if source.is_a?(String)
        end

        # @return [Hash] the lock's entries by skill; empty when it is missing or not understood
        def lock
          @lock ||= begin
            file = File.join(paths.agents, LOCK)
            skills = File.file?(file) ? JSON.parse(File.read(file)) : {}
            skills = skills["skills"] if skills.is_a?(Hash)
            skills.is_a?(Hash) ? skills : {}
          rescue JSON::ParserError
            {}
          end
        end
      end
    end
  end
end
