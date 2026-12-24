# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Sources
      # The clone of one repository source: made, and brought to a commit.
      # Every git command dota runs on a source is here.
      class Clone
        # @return [String] what the remote's default branch was at the last fetch. A ref of dota's own, because
        #   `origin/HEAD` only names a branch, and the remote may have chosen another since
        NEWEST = "refs/dota/newest"

        # @return [Array<String>] everything a recorded commit may be reachable from, and {NEWEST}
        REFSPECS = ["+HEAD:#{NEWEST}", "+refs/heads/*:refs/remotes/origin/*"].freeze

        # @return [String] the clone's own setting for the address as the configuration spells it;
        #   git makes a relative path absolute in `remote.origin.url`
        ADDRESS = "dota.address"

        # @param checkout [Checkout]
        # @param runner [Runner]
        # @param reporter [Reporter]
        # @param labels [Labels]
        # @param dry_run [Boolean]
        def initialize(checkout, runner:, reporter: nil, labels: nil, dry_run: false)
          @checkout = checkout
          @runner = runner
          @reporter = reporter
          @labels = labels
          @dry_run = dry_run
        end

        # @return [Boolean] whether it was cloned from the address the configuration has now; true for
        #   one that is damaged, which is reported and not replaced
        def current_address?
          return true unless checkout.repo? && own?

          wanted = checkout.source.repo
          kept = read("config", "--local", "--get", ADDRESS)
          return kept == wanted if kept

          origin = read("config", "--local", "--get", "remote.origin.url").to_s
          origin == wanted || made_absolute?(origin, wanted)
        end

        # @param commit [String, nil] the recorded one; nil keeps the clone where it is, a new one at the newest
        # @param newest [Boolean] go to the newest commit instead
        # @return [Boolean] whether the clone is there, at that commit
        def at?(commit:, newest: false)
          return made? && (newest || commit.nil? || dry_run || reach?(commit)) unless checkout.repo? && current_address?
          return false unless verified?
          return advanced? if newest

          commit.nil? || reach?(commit)
        end

        # @return [String, nil] the commit checked out; nil when the clone is not a repository of its own
        def commit = checkout.repo? && own? ? libgit.head { read("rev-parse", "--verify", "--quiet", "HEAD^{commit}") } : nil

        # @return [Integer] how many commits the last fetch saw that are not checked out; asks no network
        def waiting = libgit.count(NEWEST, without: "HEAD") { read("rev-list", "--count", "HEAD..#{NEWEST}").to_i }

        private

        # @return [Checkout]
        attr_reader :checkout

        # @return [Runner]
        attr_reader :runner

        # @return [Reporter]
        attr_reader :reporter

        # @return [Labels]
        attr_reader :labels

        # @return [Boolean]
        attr_reader :dry_run

        # @return [String]
        def name = checkout.source.name

        # @return [String] its address, passwords masked
        def address = Agent::Checkout.mask(checkout.source.repo)

        # @return [Boolean]
        def made?
          reporter.note("#{name}: cloning #{address}")
          return true if dry_run

          FileUtils.mkdir_p(File.dirname(checkout.dir))
          return false unless succeeds?("clone", "--quiet", "--origin", "origin", "--", checkout.source.repo, checkout.dir, verb: "clone")

          here("config", "--local", ADDRESS, checkout.source.repo)
          here("update-ref", NEWEST, "HEAD")
          true
        end

        # A clone made before {ADDRESS} has only what git wrote for a relative
        # path: the directory it ran in, a slash, and the path as given. Asks
        # no network, and holds wherever dota runs now.
        #
        # @param origin [String] `remote.origin.url`
        # @param wanted [String] the address in the configuration
        # @return [Boolean] whether git made that address absolute
        def made_absolute?(origin, wanted) = !wanted.start_with?("/") && origin.start_with?("/") && origin.end_with?("/#{wanted}")

        # @param wanted [String]
        # @return [Boolean] whether the clone is at that commit now
        def reach?(wanted)
          return true.tap { reporter.note("#{name}: would go to the recorded commit #{short(wanted)}") } if dry_run && commit != wanted
          return false unless commit == wanted || (found?(wanted) && checkout?(wanted))

          reporter.note("#{name}: at #{short(wanted)}, as recorded")
          true
        end

        # A commit that no branch leads to any more, after a force push for
        # one, may still be served when it is asked for by itself.
        #
        # @param wanted [String]
        # @return [Boolean] whether the commit is here, after a fetch if need be
        def found?(wanted)
          return true if has?(wanted)
          return false unless fetched?

          here("fetch", "--quiet", "origin", wanted) unless has?(wanted)
          return true if has?(wanted)

          reporter.bad("#{name}: the recorded commit #{short(wanted)} is no longer in #{address}. `dota refresh` moves on to the newest one and records it")
          false
        end

        # @return [Boolean]
        def advanced?
          reporter.note("#{name}: updating #{labels.short(checkout.dir)}")
          return true if dry_run

          fetched? && checkout?(NEWEST)
        end

        # @return [Boolean]
        def fetched? = succeeds?("-C", checkout.dir, "fetch", "--quiet", "--prune", "origin", *REFSPECS, verb: "fetch")

        # Detached: which branch it was on says nothing once the commit is recorded.
        #
        # @param revision [String]
        # @return [Boolean]
        def checkout?(revision)
          succeeds?("-C", checkout.dir, "checkout", "--quiet", "--detach", revision, "--", verb: "checkout", remedy: "`dota install --refetch` clones it again")
        end

        # @param wanted [String]
        # @return [Boolean]
        def has?(wanted) = !libgit.commit_named(wanted) { read("rev-parse", "--verify", "--quiet", "#{wanted}^{commit}") }.nil?

        # Asked before anything moves, a dry run included: the clone sits under
        # the home directory, which may be in git itself.
        #
        # @return [Boolean] whether git would change this clone, and not a repository around it
        def verified?
          verify!
          true
        rescue ConfigError => e
          reporter.bad("#{name}: #{e.message}")
          false
        end

        # @return [Boolean]
        def own?
          verify!
          true
        rescue ConfigError
          false
        end

        # @return [void]
        # @raise [ConfigError]
        def verify! = OwnRepository.verify!(checkout.dir, runner:, remedy: "`dota install --refetch` clones it again")

        # @return [Libgit] for a question that needs no git process
        def libgit = Libgit.new(checkout.dir)

        # @param args [Array<String>] after `git -C DIR`
        # @return [String, nil] what it printed; nil when it failed
        def read(*)
          out, _err, status = here(*)
          out.strip if status.success?
        end

        # @return [Array(String, String, Process::Status)]
        def here(*) = runner.capture("git", "-C", checkout.dir, *)

        # @param verb [String] for the failure message
        # @param remedy [String, nil]
        # @return [Boolean]
        def succeeds?(*, verb:, remedy: nil)
          _out, err, status = runner.capture("git", *)
          return true if status.success?

          said = Agent::Checkout.redact(err.lines.first.to_s.strip, address: checkout.source.repo)
          reporter.bad(["#{name}: git #{verb} failed: #{said}", remedy].compact.join(". "))
          false
        rescue Errno::ENOENT
          reporter.bad("#{name}: git is not on PATH")
          false
        end

        # @param commit [String]
        # @return [String]
        def short(commit) = commit[0, 8]
      end
    end
  end
end
