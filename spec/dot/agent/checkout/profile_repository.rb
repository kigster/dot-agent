# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"

# A real git repository standing in for the owner's private profile
# repository: seeded in a work tree, then cloned bare, so it is what a
# remote looks like to `git clone`, minus the network.
module ProfileRepository
  # @return [Hash{String => String}] a minimal profile
  PROFILE = {
    ".dot-agent.yml" => "schema_version: 1\ntype: personal-profile\n",
    "config/configuration.yml" => "sources: []\n",
    "config/AGENTS.md" => "# Instructions\n"
  }.freeze

  # Git must not read the developer's own configuration: an `insteadOf`
  # rewrite or a signing requirement there would change what a run does.
  ENVIRONMENT = {
    "GIT_CONFIG_GLOBAL" => File::NULL,
    "GIT_CONFIG_NOSYSTEM" => "1",
    "GIT_TERMINAL_PROMPT" => "0",
    "GIT_AUTHOR_NAME" => "Alan Turing", "GIT_AUTHOR_EMAIL" => "alan.turing@manchester.edu",
    "GIT_COMMITTER_NAME" => "Alan Turing", "GIT_COMMITTER_EMAIL" => "alan.turing@manchester.edu"
  }.freeze

  # The git that was first on PATH when the specs loaded: a spec may put a
  # fake `git` in front, and seeding a repository must not run that.
  GIT = ENV.fetch("PATH").split(File::PATH_SEPARATOR).map { File.join(it, "git") }.find { File.executable?(it) }

  module_function

  # The default profile repository, built once for the whole run: cloning
  # from it only reads it, and building one costs a second of git.
  #
  # @return [String] the path of a bare repository holding {PROFILE}
  def shared
    @shared ||= begin
      root = Dir.mktmpdir("dot-agent-profile-repository")
      at_exit { FileUtils.rm_rf(root) }
      create(root)
    end
  end

  # @param root [String] an existing directory to build in
  # @param files [Hash{String => String}] the repository's content
  # @return [String] the path of the bare repository
  def create(root, files: PROFILE)
    work = File.join(root, "seed")
    bare = File.join(root, "private-profile.git")
    FileUtils.mkdir_p(work)
    files.each do |name, body|
      FileUtils.mkdir_p(File.dirname(File.join(work, name)))
      File.write(File.join(work, name), body)
    end
    git(work, "init", "--quiet", "--initial-branch=main")
    git(work, "add", ".")
    git(work, "commit", "--quiet", "--allow-empty", "-m", "Seed the profile")
    git(root, "clone", "--quiet", "--bare", work, bare)
    bare
  end

  # @param dir [String]
  # @param args [Array<String>]
  # @return [void]
  # @raise [RuntimeError] when git fails
  def git(dir, *args)
    out, status = Open3.capture2e(ENVIRONMENT, GIT, *args, chdir: dir)
    raise "git #{args.join(" ")} failed: #{out}" unless status.success?
  end
end

# A `git` script for a spec to put first on PATH.
module FakeGit
  module_function

  # @param dir [String] becomes the first PATH entry
  # @param body [String] shell commands, run for `git clone` only; any other
  #   git command (Bundler runs `git ls-files` while loading the gemspec)
  #   goes to the real git
  # @return [String] dir
  def install(dir, body)
    FileUtils.mkdir_p(dir)
    path = File.join(dir, "git")
    File.write(path, "#!/bin/sh\n[ \"$1\" = clone ] || exec #{ProfileRepository::GIT} \"$@\"\n#{body}\n")
    File.chmod(0o755, path)
    dir
  end

  # A git whose clone is a lambda of the directory it is given.
  Scripted = Data.define(:action) do
    # @param _repository [Object]
    # @param into [String]
    # @return [void]
    def clone(_repository, into:) = action.call(into)
  end

  # Waits until a fake git has written its pid.
  #
  # @param file [String]
  # @return [Integer]
  def pid_from(file)
    sleep 0.02 until File.exist?(file) && !File.empty?(file)
    Integer(File.read(file))
  end

  # @param root [String] a spec's scratch directory
  # @return [Array<String>] the processes still running out of it: a fake git
  #   that outlives its spec is a leak, and one left behind by a signal spec
  #   would run for as long as the machine does
  def survivors(root)
    `ps -axo pid,command`.lines.grep(/#{Regexp.escape(root)}/).reject { it.include?("ps -axo") }
  end

  # @param pid [Integer]
  # @return [Boolean] whether a process with that pid exists
  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end
end

# Real git, with none of the developer's configuration: an `insteadOf`
# rewrite, a signing requirement or a credential helper there would change
# what a spec does. Set `fake_git` to a script to put a fake `git` in front.
RSpec.shared_context "with a hermetic git" do
  let(:root) { Dir.mktmpdir("dot-agent-spec") }
  let(:fake_git) { nil }
  let(:fake_bin) { File.join(root, "fake-bin") }
  let(:pid_file) { File.join(root, "git.pid") }
  let(:search_path) { fake_git ? "#{fake_bin}#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}" : ENV.fetch("PATH") }

  around do |example|
    FakeGit.install(fake_bin, fake_git) if fake_git
    saved = ENV.to_h
    ENV.update(ProfileRepository::ENVIRONMENT.merge("HOME" => root, "PATH" => search_path))
    example.run
  ensure
    ENV.replace(saved)
    FileUtils.rm_rf(root)
  end
end
