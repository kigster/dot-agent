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
    "GIT_AUTHOR_NAME" => "Alan Turing", "GIT_AUTHOR_EMAIL" => "alan.turing@manchester.edu",
    "GIT_COMMITTER_NAME" => "Alan Turing", "GIT_COMMITTER_EMAIL" => "alan.turing@manchester.edu"
  }.freeze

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
    out, status = Open3.capture2e(ENVIRONMENT, "git", *args, chdir: dir)
    raise "git #{args.join(" ")} failed: #{out}" unless status.success?
  end
end
