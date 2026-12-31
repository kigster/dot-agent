# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # What `list` prints: every configured source with its origin and state,
      # then how many paths each owner holds. Rendered as a string, so the
      # caller decides which stream it goes to.
      class Listing
        # @param reporter [Reporter] for colour
        # @param runner [Runner] asks git which commit a clone is on
        # @param staging [String] the staging directory
        # @param divergent [Divergent]
        def initialize(reporter:, runner:, staging:, divergent:)
          @divergent = divergent
          @reporter = reporter
          @runner = runner
          @staging = staging
        end

        # @param sources [Array<Source>, nil] nil when there is no configuration yet
        # @param manifest [Manifest]
        # @param commits [Commits] what the profile records
        # @param config_label [String] where to add a source, said when there is none
        # @param own [Array<String>] the skills about dota itself that are installed, which no source has
        # @return [String]
        def render(sources, manifest, commits:, config_label:, own: [])
          @commits = commits
          lines = [bold("Configured sources")]
          lines.concat(configured(sources, config_label))
          lines << "" << bold("Installed, by owner")
          owners = own.empty? ? manifest.owners : manifest.owners.merge(OwnSkills::OWNER => own.size)
          lines.concat(owners.empty? ? [note("nothing installed yet — install first")] : owners.sort.map { |owner, count| "  #{owner.ljust(14)} #{count}" })
          lines.join("\n") << "\n"
        end

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [Runner]
        attr_reader :runner

        # @return [String]
        attr_reader :staging

        # @return [Divergent]
        attr_reader :divergent

        # @return [Commits]
        attr_reader :commits

        # @param sources [Array<Source>, nil]
        # @param config_label [String]
        # @return [Array<String>]
        def configured(sources, config_label)
          return [note("none: there is no #{config_label} — run `dota configure` to write one, or restore it from git")] unless sources

          sources.empty? ? [note("none — add one to #{config_label}")] : sources.flat_map { describe(it) }
        end

        # @param source [Source]
        # @return [Array<String>]
        def describe(source)
          extras = source.filter_summaries + [source.adopt_summary].compact
          ["  #{source.name.ljust(14)} #{source.type.ljust(9)} #{origin(source)}  [#{state(source)}]"] +
            extras.map { "  #{" ".ljust(14)} #{reporter.paint(it, 2)}" }
        end

        # @param source [Source]
        # @return [String] where this source comes from, passwords masked
        def origin(source)
          return "the gem's own skills" if source.bundled
          return "profile #{source.local}" if source.local

          source.runs? ? Agent::Checkout.redact("$ #{source.install}") : Agent::Checkout.mask(source.repo.to_s)
        end

        # A cloned repository can say which commit it is on; a command can only
        # say whether it has left anything behind.
        #
        # @param source [Source]
        # @return [String]
        def state(source)
          return "in place" if source.local || source.bundled

          checkout = Checkout.new(source:, staging:)
          return checkout.ran? ? "installed" : "not run" if source.runs?

          clone = Clone.new(checkout, runner:)
          commit = clone.commit
          [commit ? commit[0, 8] : "not cloned", next_step(source, clone, commit)].compact.join(", ")
        end

        # From the clone, the profile and what is installed: nothing here asks
        # the network, so what is newer is what the last fetch saw.
        #
        # @param source [Source]
        # @param clone [Clone]
        # @param commit [String, nil] the one checked out
        # @return [String, nil] what differs, and the command for it
        def next_step(source, clone, commit)
          recorded = commits.of(source)
          return "recorded #{recorded[0, 8]}: run `dota install#{" --overwrite" if commit}`" if recorded && recorded != commit
          return unless commit

          keys = divergent.keys(source)
          return "#{keys.join(", ")} not at the recorded commit: run `dota install --overwrite`" if keys.any?

          waiting = clone.waiting
          "#{waiting} newer #{waiting == 1 ? "commit" : "commits"} at the last fetch: run `dota refresh`" if waiting.positive?
        end

        # @param text [String]
        # @return [String]
        def bold(text) = reporter.paint(text, 1)

        # @param text [String]
        # @return [String]
        def note(text) = "  #{reporter.paint("·", 2)} #{text}"
      end
    end
  end
end
