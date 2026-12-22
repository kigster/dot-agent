# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # What to know before gathered files are committed: which look like they
      # hold a secret, and which git will leave out.
      class Warnings
        # @return [Hash{Regexp => String}] file names that usually mean a secret
        NAMES = {
          /\A\.env(?!\.(?:example|sample|template)\z)/i => "an environment file",
          /\.(?:pem|key|p12|pfx|jks|keystore)\z/i => "a key file",
          /\Aid_(?:rsa|dsa|ecdsa|ed25519)\z/ => "an SSH key",
          /\A(?:\.netrc|\.npmrc|\.pypirc|credentials(?:\.\w+)?|secrets?\.\w+)\z/i => "a credentials file"
        }.freeze

        # @return [Hash{Regexp => String}] text that usually is one
        CONTENTS = {
          /-----BEGIN (?:[A-Z]+ )*PRIVATE KEY/n => "a private key",
          /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/n => "an AWS key",
          /\b(?:gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40})/n => "a GitHub token",
          /\bglpat-[\w-]{20}/n => "a GitLab token",
          /\bsk-[A-Za-z0-9_-]{24}/n => "an API key",
          /\b[sr]k_live_[A-Za-z0-9]{20}/n => "a Stripe key",
          /\bxox[abeoprs]-[A-Za-z0-9-]{10}/n => "a Slack token",
          /\bAIza[\w-]{35}/n => "a Google API key",
          /\b(?:api[_-]?key|secret|token|password|passwd)\b["']?\s*[:=]\s*["'][^"'\s$<{]{12,}["']/in => "a password or token"
        }.freeze

        # @return [Integer] how much of each file is read
        LIMIT = 2 * 1024 * 1024

        # @param profile [String]
        # @param reporter [Reporter]
        # @param runner [Sources::Runner]
        # @param label [Sources::Labels]
        def initialize(profile:, reporter:, runner:, label:)
          @profile = profile
          @reporter = reporter
          @runner = runner
          @label = label
        end

        # Names each suspicious file, never what is in it.
        #
        # @param candidates [Array<Candidate>]
        # @return [Boolean] whether there is any
        def secrets?(candidates)
          found = candidates.flat_map { |candidate| files(candidate.real).map { [candidate, it, suspicion(it)] } }.select(&:last)
          found.each do |candidate, file, what|
            reporter.warn("#{label.tilde(File.join(candidate.path, file.delete_prefix("#{candidate.real}/")))} looks like it holds #{what}, " \
                          "and your profile is a git repository")
          end
          found.any?
        end

        # What the profile's .gitignore keeps out never reaches another machine.
        #
        # @return [void]
        def ignored
          out, _err, status = runner.capture("git", "--no-optional-locks", "-C", profile, "ls-files", "-z",
                                             "--others", "--ignored", "--exclude-standard", "--", Vault::FOLDER)
          return unless status.success?

          out.split("\0").each { reporter.warn("git ignores #{it}, so other machines will not get it") }
        rescue Errno::ENOENT
          nil
        end

        private

        # @return [String]
        attr_reader :profile

        # @return [Reporter]
        attr_reader :reporter

        # @return [Sources::Runner]
        attr_reader :runner

        # @return [Sources::Labels]
        attr_reader :label

        # @param path [String]
        # @return [Array<String>] every file in it, links followed as the copy follows them
        def files(path)
          return [path] unless File.directory?(path)

          (Dir.children(path) - [".git"]).sort.flat_map { files(File.join(path, it)) }
        end

        # @param file [String]
        # @return [String, nil]
        def suspicion(file)
          named = NAMES.find { |pattern, _| File.basename(file).match?(pattern) }
          return named.last if named

          text = File.binread(file, LIMIT).to_s
          CONTENTS.find { |pattern, _| text.match?(pattern) }&.last
        end
      end
    end
  end
end
