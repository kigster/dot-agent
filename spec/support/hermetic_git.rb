# frozen_string_literal: true

require "open3"
require_relative "git_cache"
require_relative "git_in_process"

# The one way a spec runs git. A developer's global configuration must never
# reach a spec: a machine that signs every commit would sign each throwaway
# one with the real key (and wait on a passphrase prompt), a global
# `core.hooksPath` would run the developer's hooks inside a temporary
# repository, and the suite would then pass or fail on whose laptop it ran.
#
# So every call here ignores the global and system configuration, never
# prompts, signs nothing, runs no hook, and commits as a fictional author.
# `git` raises when git fails, so a seed that did not happen cannot turn an
# example into a pass that tests nothing. `spec/hermetic_git_spec.rb`
# fails the build when a spec runs git any other way.
module HermeticGit
  # The git that was first on PATH when the specs loaded: a spec may put a
  # fake `git` in front, and seeding a repository must not run that.
  #
  # @return [String, nil]
  GIT = ENV.fetch("PATH").split(File::PATH_SEPARATOR).map { File.join(it, "git") }.find { File.executable?(it) }

  # @return [Hash{String => String}] what makes git independent of the machine it runs on
  ENVIRONMENT = {
    "GIT_CONFIG_GLOBAL" => File::NULL,
    "GIT_CONFIG_NOSYSTEM" => "1",
    "GIT_TERMINAL_PROMPT" => "0",
    "GIT_AUTHOR_NAME" => "Alan Turing", "GIT_AUTHOR_EMAIL" => "alan.turing@manchester.edu",
    "GIT_COMMITTER_NAME" => "Alan Turing", "GIT_COMMITTER_EMAIL" => "alan.turing@manchester.edu"
  }.freeze

  # Passed before every subcommand: no signing, whatever configuration says,
  # and no hooks.
  #
  # @return [Array<String>]
  OPTIONS = ["-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", "-c", "core.hooksPath=#{File::NULL}"].freeze

  # Variables that change nothing about how a repository is made.
  #
  # @return [Array<String>]
  HARMLESS = %w[HOME USER NO_COLOR].freeze

  # @return [Hash{String => Array<String>}]
  SHORT = { "-q" => ["--quiet"], "-b" => ["--initial-branch"], "-A" => ["--all"], "-qm" => ["--quiet", "-m"] }.freeze

  module_function

  # @param dir [String] the repository, or the directory to run in
  # @param args [Array<String>] the git subcommand and its arguments
  # @param env [Hash{String => String}] overrides of {ENVIRONMENT}, for a spec that needs
  #   a global configuration of its own
  # @return [Array(String, String, Process::Status)] standard output, standard error and the exit status
  def run(dir, *, env: {})
    Open3.capture3(ENVIRONMENT.merge(env), GIT, *OPTIONS, "-C", dir, *)
  end

  # Runs git, or does the same without starting it, where that is known to be
  # the same: {GitCache} for `init` and `clone`, {GitInProcess} for `add`,
  # `commit` and `push`. An `env` that could change what git does runs git.
  #
  # @param dir [String]
  # @param args [Array<String>]
  # @param env [Hash{String => String}]
  # @return [String] standard output
  # @raise [RuntimeError] when git fails
  def git(dir, *args, env: {})
    known = (env.to_a - ENVIRONMENT.to_a).all? { |name, _| HARMLESS.include?(name) } && in_process?(dir, *spelled_out(args))
    known ? "" : git!(dir, *args, env:)
  end

  # @param args [Array<String>] a git command
  # @return [Array<String>] the same, with its options in one spelling
  def spelled_out(args)
    args.flat_map { SHORT.fetch(it, [it]) }.join("\0").gsub("--initial-branch\0", "--initial-branch=").split("\0")
  end

  # @param dir [String]
  # @param args [Array<String>] as {spelled_out} gives them
  # @return [Boolean] whether it is done; when not, nothing was changed
  def in_process?(dir, *args)
    case args
    in ["init", "--quiet", *flags] then init?(dir, flags)
    in ["clone", "--quiet", *flags, String => source, String => target] if (flags - ["--bare"]).empty?
      GitCache.clone(File.expand_path(source, dir), File.expand_path(target, dir), key: flags) { git!(dir, *args) }
      true
    in ["add", "--all"] then GitInProcess.add?(dir)
    in ["commit", "--quiet", "-m", message] then GitInProcess.commit?(dir, message)
    in ["push", "--quiet", *flags, "origin", branch] if (flags - ["-u"]).empty? && plain_origin?(dir)
      GitInProcess.push?(dir, branch, upstream: flags.any?)
    else false
    end
  end

  # Runs git, always.
  #
  # @param dir [String]
  # @param args [Array<String>]
  # @param env [Hash{String => String}]
  # @return [String] standard output
  # @raise [RuntimeError] when git fails
  def git!(dir, *args, env: {})
    out, err, status = run(dir, *args, env:)
    raise "git #{args.join(" ")} failed: #{err}#{out}" unless status.success?

    out
  end

  # Stages everything and commits it.
  #
  # @param dir [String] a repository
  # @param message [String]
  # @return [String] standard output of the commit
  # @raise [RuntimeError] when git fails
  def commit_all(dir, message = "seed", env: {})
    git(dir, "add", "-A", env:)
    git(dir, "commit", "--quiet", "-m", message, env:)
  rescue RuntimeError
    git!(dir, "commit", "--quiet", "--allow-empty", "-m", message, env:)
  end

  # @param dir [String] where git runs
  # @param flags [Array<String>] what follows `init --quiet`
  # @return [Boolean] whether it is done
  def init?(dir, flags)
    options, paths = flags.partition { it.start_with?("-") }
    return false unless paths.size < 2 && options.all? { it.match?(/\A--(bare|initial-branch=.+)\z/) }

    GitCache.init(File.expand_path(paths.first || ".", dir), bare: options.include?("--bare"), key: options) { git!(dir, "init", "--quiet", *flags) }
    true
  end

  # @param dir [String]
  # @return [Boolean] whether origin is one repository on this disk, without hooks that a push would run
  def plain_origin?(dir)
    config = File.join(dir, ".git/config")
    addresses = File.file?(config) ? File.read(config).scan(/^\s*(?:push)?url = (.*)$/).flatten : []
    addresses.one? && File.directory?(File.join(addresses.first, "objects")) && Dir.glob("hooks/*", base: addresses.first).all? { it.end_with?(".sample") }
  end
end
