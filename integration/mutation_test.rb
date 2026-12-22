# frozen_string_literal: true

require "etc"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "journey"
require_relative "mutations"

module Integration
  # Tests the integration test: a check that stays green when what it checks is
  # broken is worse than none. It runs the test once as it is, to learn its
  # checks, then once per {Mutation}, each in a copy of the checkout of its own.
  class MutationTest
    # @return [String]
    ROOT = CleanRoom::ROOT

    # @param mutations [Array<Mutation>]
    # @param out [IO]
    # @param jobs [Integer] how many run at once
    def initialize(mutations: MUTATIONS, out: $stdout, jobs: [Etc.nprocessors - 2, 1].max)
      @mutations = mutations
      @out = out
      @jobs = jobs
    end

    # @return [Boolean] whether every check has a mutation, and every mutation turned its check red
    def call
      transcript, status = Dir.mktmpdir("dot-agent-mutation") { |copy| test(copy_checkout(copy)) }
      return out.puts("the integration test fails before anything is broken:\n#{transcript}") && false unless status.success?

      problems = unproven(transcript) + in_parallel { verdict(it) }.compact
      out.puts("", problems.empty? ? "#{mutations.size} mutations, and each turned its check red" : problems)
      problems.empty?
    end

    # @param transcript [String]
    # @param result [String] "ok" or "FAILED"
    # @return [Array<Array(String, String)>] the step and the name of every check with that result
    def self.checks(transcript, result)
      step = "setup"
      transcript.lines(chomp: true).filter_map do |line|
        step = Journey::STEPS.fetch(Regexp.last_match(1).to_i - 1) if line =~ %r{\A# (\d+)/\d+ }
        [step, line.delete_prefix("  #{result}  ")] if line.start_with?("  #{result}  ")
      end
    end

    private

    # @return [Array<Mutation>]
    attr_reader :mutations

    # @return [IO]
    attr_reader :out

    # @return [Integer]
    attr_reader :jobs

    # @param transcript [String] of the run with nothing broken
    # @return [Array<String>] a line for every check of a step that no mutation breaks
    def unproven(transcript)
      proven = mutations.map { [it.step, it.check] }
      proven += Journey::STEPS.map { [it, INVARIANT] } if proven.any? { |(_, check)| check == INVARIANT }
      (self.class.checks(transcript, "ok").reject { |(step, _)| step == "setup" } - proven).map { |step, check| "no mutation breaks #{step}: #{check}" }
    end

    # @param mutation [Mutation]
    # @return [String, nil] what is wrong; nil when the check it names went red, and first
    def verdict(mutation)
      transcript, status = Dir.mktmpdir("dot-agent-mutation") do |copy|
        copy_checkout(copy)
        file = File.join(copy, mutation.file)
        text = File.read(file)
        next "#{mutation.file} does not say #{mutation.from.inspect} exactly once" unless text.scan(mutation.from).one?

        File.write(file, text.sub(mutation.from) { mutation.to })
        test(copy)
      end
      return report(mutation, transcript) unless status

      failed = self.class.checks(transcript, "FAILED")
      report(mutation, ("exit #{status.exitstatus}, failed: #{failed.inspect}; #{transcript.lines.grep(/FAILED:/).first}" \
                        unless status.exitstatus == 1 && failed == [[mutation.step, mutation.check]]))
    end

    # @param mutation [Mutation]
    # @param problem [String, nil]
    # @return [String, nil]
    def report(mutation, problem)
      out.puts("#{problem ? "NOT CAUGHT" : "red"}  #{mutation.step}: #{mutation.check}  (#{mutation.file})\n")
      "#{mutation.step}: #{mutation.check} (#{mutation.file}): #{problem}" if problem
    end

    # Every tracked and new file, as a repository of its own: the gemspec asks git what to package.
    #
    # @param copy [String] an empty directory
    # @return [String] the same
    def copy_checkout(copy)
      listed, = Open3.capture2("git", "-C", ROOT, "ls-files", "-z", "--cached", "--others", "--exclude-standard")
      listed.split("\0").uniq.each do |file|
        next unless File.exist?(File.join(ROOT, file))

        FileUtils.mkdir_p(File.dirname(File.join(copy, file)))
        FileUtils.copy_entry(File.join(ROOT, file), File.join(copy, file))
      end
      [%w[init --quiet], %w[add --all --force]].each { system("git", "-C", copy, *it, exception: true) }
      copy
    end

    # @param copy [String]
    # @return [Array(String, Process::Status)]
    def test(copy) = Open3.capture2e(RbConfig.ruby, File.join(copy, "bin", "integration-test"))

    # @yieldparam mutation [Mutation]
    # @return [Array] the answer for each mutation, in their order
    def in_parallel(&check)
      queue = mutations.each_with_index.to_a.then { |all| Queue.new(all).close }
      answers = Array.new(mutations.size)
      Array.new(jobs) do
        Thread.new do
          while (mutation, index = queue.pop)
            answers[index] = check.call(mutation)
          end
        end
      end.each(&:join)
      answers
    end
  end
end
