# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::OwnRepository do
  subject(:verify) { described_class.verify!(directory, runner: Dot::Agent::Sources.runner, remedy: "repair it") }

  let(:root) { File.realpath(Dir.mktmpdir("dot-agent-own")) }
  let(:home) { File.join(root, "home") }
  let(:directory) { File.join(home, "profile") }

  before do
    FileUtils.mkdir_p(home)
    HermeticGit.git(home, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.commit_all(home, "Dotfiles")
  end

  after { FileUtils.rm_rf(root) }

  shared_examples "a repository of its own" do
    it { expect { verify }.not_to raise_error }
  end

  shared_examples "the repository of the home directory" do
    it { expect { verify }.to raise_error(Dot::Agent::ConfigError, /profile is not a git repository of its own: git would use the one at #{Regexp.escape(home)}\. .*repair it/) }
  end

  describe "an ordinary repository" do
    before { HermeticGit.git(home, "init", "--quiet", directory) }

    it_behaves_like "a repository of its own"
  end

  describe "a link to an ordinary repository" do
    before do
      HermeticGit.git(root, "init", "--quiet", File.join(root, "real"))
      File.symlink(File.join(root, "real"), directory)
    end

    it_behaves_like "a repository of its own"
  end

  describe "a linked worktree" do
    before do
      HermeticGit.git(root, "init", "--quiet", "--initial-branch", "main", File.join(root, "main"))
      HermeticGit.commit_all(File.join(root, "main"), "Main")
      HermeticGit.git(File.join(root, "main"), "worktree", "add", "--quiet", "-b", "side", directory)
    end

    it_behaves_like "a repository of its own"
  end

  describe "a submodule" do
    before do
      HermeticGit.git(root, "init", "--quiet", "--initial-branch", "main", File.join(root, "main"))
      HermeticGit.commit_all(File.join(root, "main"), "Main")
      HermeticGit.git(home, "-c", "protocol.file.allow=always", "submodule", "--quiet", "add", File.join(root, "main"), "profile")
    end

    it_behaves_like "a repository of its own"
  end

  describe "a separate git directory" do
    before { HermeticGit.git(root, "init", "--quiet", "--separate-git-dir", File.join(root, "profile.git"), directory) }

    it_behaves_like "a repository of its own"
  end

  describe "a .git that links to the home directory's" do
    before do
      FileUtils.mkdir_p(directory)
      File.symlink(File.join(home, ".git"), File.join(directory, ".git"))
    end

    it_behaves_like "the repository of the home directory"
  end

  describe "a .git file that names the home directory's" do
    before do
      FileUtils.mkdir_p(directory)
      File.write(File.join(directory, ".git"), "gitdir: #{File.join(home, ".git")}\n")
    end

    it_behaves_like "the repository of the home directory"
  end
end
