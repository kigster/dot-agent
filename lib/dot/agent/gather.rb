# frozen_string_literal: true

module Dot
  module Agent
    # Copies the skills and plugins somebody had before dota into the private
    # profile, so that `install` can put them on every machine:
    # `src/vendor/skills/<vendor>/<name>` and `src/vendor/plugins/<vendor>/<name>`.
    #
    # It reads the agents' folders and writes only in the profile. What dota
    # installed, what is an agent's own and what a marketplace installed is
    # passed over; nothing already in the profile is replaced. Every question is
    # asked before the first file is written, so cancelling one changes nothing.
    #
    # @example
    #   Dot::Agent::Gather.new(paths:, reporter:, prompt: TTY::Prompt.new).call(except: ["~/.codex/skills"])
    class Gather
      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param prompt [#ask, #yes?, nil] asks at a terminal; nil when there is none
      # @param runner [Sources::Runner] runs git
      def initialize(paths:, reporter:, prompt:, runner: Sources::Runner.new)
        @paths = paths.with(profile: File.exist?(paths.profile) ? File.realpath(paths.profile) : paths.profile)
        @reporter = reporter
        @prompt = prompt
        @runner = runner
        @label = Sources::Labels.new(work: paths.work, home: paths.home)
        @left = []
        @added = []
      end

      # @param except [Array<String>] directories to leave out
      # @param skills [Array<String>, nil] take only the skills of these names, and no plugins; nil takes everything
      # @param dry_run [Boolean] say what would be copied, ask nothing, change nothing
      # @return [void]
      # @raise [UsageError] for a directory in `except` that is not there, or no name in `skills`
      # @raise [ConfigError] when there is no valid profile or configuration
      # @raise [Incomplete] at the end, when something that was asked for could not be taken
      # @raise [Interrupt] when a question is cancelled; nothing has been written then
      def call(except: [], skills: nil, dry_run: false)
        raise UsageError, "--skills names no skill" if skills == []

        excluded = directories(except)
        ConfigurationCheck.call(paths:, reporter:)
        chosen = choose(find(excluded, skills), dry_run:)
        warnings = Warnings.new(profile: paths.profile, reporter:, runner:, label:)
        suspects = warnings.secrets?(chosen)
        copy(chosen, dry_run:)
        Registration.new(paths:, reporter:).call(planned: chosen, dry_run:)
        offer(warnings, suspects) unless dry_run
        reporter.note("dry run: nothing was written") if dry_run
        raise Incomplete, left if left.any?
      end

      private

      # @return [Paths] with the profile's links resolved
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [#ask, #yes?, nil]
      attr_reader :prompt

      # @return [Sources::Runner]
      attr_reader :runner

      # @return [Sources::Labels] shows paths with ~
      attr_reader :label

      # @return [Array<String>] what was asked for and not taken, for {Incomplete}
      attr_reader :left

      # @return [Array<String>] the copies of this run, and of an earlier one that are still wanted, relative to the profile
      attr_reader :added

      # @param given [Array<String>]
      # @return [Array<String>] absolute, with and without their links resolved
      # @raise [UsageError]
      def directories(given)
        given.flat_map do |directory|
          path = File.expand_path(directory.sub(%r{\A~(?=/|\z)}) { paths.home })
          raise UsageError, "--except: there is no directory #{directory}" unless File.directory?(path)

          [path, File.realpath(path)]
        end.uniq
      end

      # @param excluded [Array<String>]
      # @param names [Array<String>, nil]
      # @return [Array<Candidate>]
      def find(excluded, names)
        findings = Finder.new(paths:, runner:).call(excluded:)
        findings = narrow(findings, names) if names
        findings.refused.each do |path, reason|
          reporter.bad("#{label.tilde(path)} not taken: #{reason}")
          left << File.basename(path)
        end
        findings.passed_over.each { |path, reason| reporter.note("#{label.tilde(path)} not taken: #{reason}") }
        reporter.note("#{findings.installed.size} installed by dota, passed over") if findings.installed.any?
        findings.candidates
      end

      # @param findings [Findings]
      # @param names [Array<String>]
      # @return [Findings] only the skills of those names
      def narrow(findings, names)
        (names - findings.skill_names).each do |name|
          reporter.bad("#{name}: #{findings.installed.include?(name) ? "installed by dota already" : "no skill of that name found"}")
          left << name
        end
        findings.only_skills(names)
      end

      # One of each name: what the profile already has is dropped first, so
      # nobody is asked about a skill that would not be copied anyway.
      #
      # @param candidates [Array<Candidate>]
      # @param dry_run [Boolean]
      # @return [Array<Candidate>]
      def choose(candidates, dry_run:)
        vault = Vault.new(profile: paths.profile)
        chooser = Chooser.new(reporter:, label:, prompt: (prompt unless dry_run), dry_run:)
        candidates.group_by(&:key).values.sort_by { it.first.name.downcase }.filter_map do |copies|
          next if kept?(vault.existing(copies.first), copies)

          chooser.call(copies).tap { left << copies.first.name if it.nil? && !dry_run }
        end
      end

      # @param existing [String, nil] what the profile has under that name
      # @param copies [Array<Candidate>]
      # @return [Boolean] whether the profile's is kept
      def kept?(existing, copies)
        return false unless existing

        name = copies.first.name
        if copies.any? { it.sha256 == SafePath.content_fingerprint(existing) }
          reporter.note("#{name} is already in your profile")
          relative = existing.delete_prefix("#{paths.profile}/")
          added << relative if relative.start_with?("#{Vault::FOLDER}/")
        else
          reporter.warn("#{name} not taken: your profile has a different one at #{label.tilde(existing)}, which is kept")
        end
        true
      end

      # @param chosen [Array<Candidate>]
      # @param dry_run [Boolean]
      # @return [void]
      # @raise [Error] when a copy fails, or is not what was looked at
      def copy(chosen, dry_run:)
        return reporter.note("nothing new to gather") if chosen.empty?
        return chosen.each { announce(it, "would be copied") } if dry_run

        Inventory.open(chosen) do |inventory|
          vault = Vault.new(profile: paths.profile)
          inventory.each do |row|
            vault.store(row)
            added << Vault.relative(row)
            announce(row, "copied")
          end
        end
      end

      # @param row [Candidate, Inventory::Row]
      # @param what [String]
      # @return [void]
      def announce(row, what) = reporter.ok("#{label.tilde(row.path)} #{what} to #{Vault.relative(row)}")

      # Offers to commit what was gathered and the configuration, and nothing
      # else that may be under way in the profile. A person decides about
      # something that looks like a secret with the file open, not by pressing
      # Enter on a question that also pushes it.
      #
      # @param warnings [Warnings]
      # @param suspects [Boolean] whether something copied looks like a secret
      # @return [void]
      def offer(warnings, suspects)
        warnings.ignored
        reporter.warn("look at those files before you commit; dota does not offer to commit them for you") if suspects
        ProfileSync.new(paths:, reporter:, prompt: (prompt unless suspects), runner:, finished: "gathering").call(only: changed)
      end

      # @return [Array<String>] what a commit of this takes: git refuses a path that has nothing to commit
      def changed
        git = ProfileGit.new(directory: paths.profile, runner:)
        return [] unless git.repository? && added.any?

        [*added, "config/configuration.yml"].select { git.changes(it).any? }
      rescue ConfigError => e
        reporter.warn(e.message)
        []
      end
    end
  end
end
