# frozen_string_literal: true

require "open3"
require "tmpdir"
require_relative "support/slow_git"

module CreateWorktreeSpec
  # What one run of the script left behind: STDOUT, STDERR and the exit status.
  Result = Data.define(:out, :err, :status) do
    # @return [Boolean]
    def success? = status.success?

    # @return [Integer]
    def exitstatus = status.exitstatus
  end
end

# `resources/bin/create-worktree` is a shell executable, so it is tested the way
# it is used: against throwaway git repositories, with a bare repository as
# `origin` and a real `git worktree add` behind every example. Git's global and
# system configuration are switched off so a developer's hooks and excludes
# cannot change the outcome.
RSpec.describe "resources/bin/create-worktree" do
  subject(:result) { run(*options, *words, chdir: chdir) }

  let(:script) { File.expand_path("../resources/bin/create-worktree", __dir__) }
  let(:root) { Dir.mktmpdir("create-worktree") }
  let(:origin) { File.join(File.realpath(root), "origin.git") }
  let(:main) { File.join(File.realpath(root), "main") }
  let(:worktree) { File.join(main, ".worktrees", "fix-login-bug") }
  let(:chdir) { main }
  let(:words) { %w[fix login bug] }
  let(:options) { [] }
  let(:git_config_global) { File::NULL }
  let(:with_origin) { true }
  let(:seed_options) { {} }
  let(:local_default) { "main" }
  let(:default_branch) { "main" }
  let(:gitignore) { File.join(main, ".gitignore") }
  let(:git_env) do
    {
      "GIT_CONFIG_GLOBAL" => git_config_global, "GIT_CONFIG_NOSYSTEM" => "1", "HOME" => root,
      "GIT_AUTHOR_NAME" => "Alan Turing", "GIT_AUTHOR_EMAIL" => "alan.turing@manchester.edu",
      "GIT_COMMITTER_NAME" => "Alan Turing", "GIT_COMMITTER_EMAIL" => "alan.turing@manchester.edu",
      "NO_COLOR" => "1", "USER" => "alan"
    }
  end

  before { with_origin ? seed(**seed_options) : seed_local }

  after { FileUtils.remove_entry(root) if File.directory?(root) }

  # @return [String] git's STDOUT
  def git(dir, *) = HermeticGit.git(dir, *, env: git_env)

  # @return [CreateWorktreeSpec::Result]
  def run(*, chdir: main)
    CreateWorktreeSpec::Result.new(*Open3.capture3(git_env, script, *, chdir: chdir))
  end

  # A clone of a bare origin with one commit pushed, a tracked .gitignore, and
  # an ignored .env that only the primary checkout holds.
  def seed(gitignore_body: ".env\n", set_head: true)
    git(root, "init", "-q", "--bare", "-b", default_branch, origin)
    git(root, "clone", "-q", origin, main)
    git(main, "config", "remote.origin.followRemoteHEAD", "never")
    File.write(gitignore, gitignore_body) if gitignore_body
    File.write(File.join(main, "tracked.txt"), "tracked\n")
    git(main, "add", "-A")
    git(main, "commit", "-qm", "seed")
    git(main, "push", "-q", "origin", default_branch)
    git(main, "remote", "set-head", "origin", default_branch) if set_head
    File.write(File.join(main, ".env"), "SECRET=from-main\n")
  end

  def seed_local
    FileUtils.mkdir_p(main)
    git(main, "init", "-q", "-b", local_default)
    File.write(gitignore, ".env\n")
    git(main, "add", "-A")
    git(main, "commit", "-qm", "seed")
  end

  def push_from_another_clone(name = "other")
    other = File.join(root, name)
    git(root, "clone", "-q", origin, other)
    File.write(File.join(other, "remote.txt"), "remote #{name}\n")
    git(other, "add", "-A")
    git(other, "commit", "-qm", "remote")
    git(other, "push", "-q", "origin", default_branch)
  end

  def branches = git(main, "branch", "--list").split("\n").map { |line| line.delete("*+ ") }
  def remote_refs = git(main, "for-each-ref", "refs/remotes")
  def fetch_head = File.join(main, ".git", "FETCH_HEAD")

  # What a refusal must leave alone. A fetch is allowed to happen first.
  def project_state
    [File.exist?(gitignore) && File.binread(gitignore), branches, File.exist?(File.join(main, ".worktrees"))]
  end

  # Everything a read-only run must leave alone.
  def snapshot
    [File.exist?(gitignore) && File.binread(gitignore), branches, remote_refs,
     File.exist?(fetch_head), File.exist?(File.join(main, ".worktrees"))]
  end

  describe "the happy path" do
    it "exits 0, prints the path", :aggregate_failures do
      expect(result.out).to eq("#{worktree}\n")
      expect(result).to be_success
    end

    it "creates the worktree under .worktrees without the user prefix" do
      result
      expect(File).to exist(File.join(worktree, "tracked.txt"))
    end

    it "names the branch from the words through create-branch-name" do
      result
      expect(branches).to include("alan/fix-login-bug")
    end

    it "checks the new branch out in the worktree" do
      result
      expect(git(worktree, "rev-parse", "--abbrev-ref", "HEAD").strip).to eq("alan/fix-login-bug")
    end

    it "sets no upstream on the branch" do
      result
      _out, _err, status = HermeticGit.run(main, "config", "--get", "branch.alan/fix-login-bug.remote", env: git_env)
      expect(status).not_to be_success
    end
  end

  describe "where it runs from" do
    context "when in a subdirectory of the primary" do
      let(:chdir) { FileUtils.mkdir_p(File.join(main, "sub", "dir")).first }

      its(:out) { is_expected.to eq("#{worktree}\n") }
    end

    context "when inside another worktree" do
      let(:chdir) { File.join(root, "sibling") }

      before { git(main, "worktree", "add", "-q", chdir, "-b", "sibling") }

      its(:out) { is_expected.to eq("#{worktree}\n") }
    end

    context "when the path holds spaces" do
      let(:main) { File.join(File.realpath(root), "sp ace", "main") }

      its(:out) { is_expected.to eq("#{worktree}\n") }

      it "seeds the .env" do
        result
        expect(File.read(File.join(worktree, ".env"))).to eq("SECRET=from-main\n")
      end
    end

    context "when outside a git repository" do
      let(:chdir) { FileUtils.mkdir_p(File.join(root, "plain")).first }

      its(:err) { is_expected.to include('not inside a git repository') }
      its(:exitstatus) { is_expected.to eq(1) }
    end

    context "when git lists the worktrees slowly" do
      let(:git_env) { super().merge("PATH" => SlowGit.path(File.join(root, "slow"))) }

      before { git(main, "worktree", "add", "-q", "-b", "other", File.join(root, "other")) }

      it "exits 0, prints the path", :aggregate_failures do
        expect(result.exitstatus).to eq(0)
        expect(result.out).to eq("#{worktree}\n")
      end

      it "still seeds the worktree" do
        result
        expect(File.read(File.join(worktree, ".env"))).to eq("SECRET=from-main\n")
      end
    end
  end

  describe "the base" do
    before do
      File.write(File.join(main, "later.txt"), "later\n")
      git(main, "add", "-A")
      git(main, "commit", "-qm", "local only")
      git(main, "branch", "release", "HEAD")
      git(main, "reset", "-q", "--hard", "HEAD~1")
    end

    it "defaults to origin's default branch, not the local one" do
      result
      expect(File).not_to exist(File.join(worktree, "later.txt"))
    end

    context "with --base naming a local branch" do
      let(:options) { %w[--base release] }

      it "cuts from that branch" do
        result
        expect(File).to exist(File.join(worktree, "later.txt"))
      end
    end

    context "with a --base that does not exist" do
      let(:options) { %w[--base nope] }

      its(:err) { is_expected.to include('base ref does not exist') }
      its(:exitstatus) { is_expected.to eq(1) }
    end
  end

  describe "fetching" do
    before { push_from_another_clone }

    it "picks up commits pushed to origin since the clone" do
      result
      expect(File).to exist(File.join(worktree, "remote.txt"))
    end

    it "fast-forwards a clean primary on the default branch" do
      result
      expect(git(main, "rev-parse", "main")).to eq(git(origin, "rev-parse", "main"))
    end

    context "when the primary has uncommitted changes" do
      before do
        File.write(File.join(main, "scratch.txt"), "wip\n")
        result
      end

      it "leaves the local branch where it was, still fetches origin", :aggregate_failures do
        expect(git(main, "rev-parse", "main")).not_to eq(git(origin, "rev-parse", "main"))
        expect(git(main, "rev-parse", "origin/main")).to eq(git(origin, "rev-parse", "main"))
      end

      it "says why it did not pull" do
        expect(result.err).to include("not pulling: the primary checkout has uncommitted changes")
      end
    end

    context "when the primary is on another branch" do
      before do
        git(main, "checkout", "-q", "-b", "topic")
        result
      end

      it "does not switch the primary's branch, does not advance the local default branch", :aggregate_failures do
        expect(git(main, "rev-parse", "--abbrev-ref", "HEAD").strip).to eq("topic")
        expect(git(main, "rev-parse", "main")).not_to eq(git(origin, "rev-parse", "main"))
        # still fetches origin
        expect(git(main, "rev-parse", "origin/main")).to eq(git(origin, "rev-parse", "main"))
      end

      it "says why it did not pull" do
        expect(result.err).to include("not pulling: the primary checkout is on topic, not main")
      end
    end

    context "with --base naming a branch another clone pushed after the clone" do
      let(:options) { %w[--base origin/newfeat] }

      before do
        other = File.join(root, "other-feature")
        git(root, "clone", "-q", origin, other)
        git(other, "checkout", "-q", "-b", "newfeat")
        File.write(File.join(other, "newfeat.txt"), "new\n")
        git(other, "add", "-A")
        git(other, "commit", "-qm", "newfeat")
        git(other, "push", "-q", "origin", "newfeat")
      end

      it "cuts from the fetched branch while the primary is clean on main" do
        result
        expect(File).to exist(File.join(worktree, "newfeat.txt"))
      end
    end

    context "with --base naming a branch another clone later updated" do
      let(:options) { %w[--base origin/release] }

      before do
        git(main, "push", "-q", "origin", "main:release")
        git(main, "fetch", "-q", "origin")
        other = File.join(root, "other2")
        git(root, "clone", "-q", "-b", "release", origin, other)
        File.write(File.join(other, "release-update.txt"), "update\n")
        git(other, "add", "-A")
        git(other, "commit", "-qm", "release update")
        git(other, "push", "-q", "origin", "release")
      end

      it "cuts from the updated commit, not the stale one" do
        result
        expect(File).to exist(File.join(worktree, "release-update.txt"))
      end
    end

    context "when only the script's own .gitignore line is uncommitted" do
      before do
        run("fix", "first", "thing")
        push_from_another_clone("other-late")
      end

      it "still fast-forwards the primary" do
        run("fix", "second", "thing")
        expect(git(main, "rev-parse", "main")).to eq(git(origin, "rev-parse", "main"))
      end
    end

    {
      "HEAD's .gitignore lacks a final newline" => ".env",
      "HEAD's .gitignore ends in blank lines" => ".env\n\n\n"
    }.each do |label, body|
      context "when #{label}" do
        let(:seed_options) { { gitignore_body: body } }

        before do
          run("fix", "first", "thing")
          push_from_another_clone("other-late")
        end

        it "still counts the script's own block as clean" do
          run("fix", "second", "thing")
          expect(git(main, "rev-parse", "main")).to eq(git(origin, "rev-parse", "main"))
        end
      end
    end

    context "when HEAD has no .gitignore" do
      let(:seed_options) { { gitignore_body: nil } }

      before do
        FileUtils.rm_f(File.join(main, ".env"))
        run("fix", "first", "thing")
        push_from_another_clone("other-late")
      end

      it "still counts the script's own block as clean" do
        run("fix", "second", "thing")
        expect(git(main, "rev-parse", "main")).to eq(git(origin, "rev-parse", "main"))
      end
    end

    context "when the script's block comes with another change" do
      before do
        run("fix", "first", "thing")
        push_from_another_clone("other-late")
      end

      it "does not fast-forward past a tracked file edit" do
        File.write(File.join(main, "tracked.txt"), "edited\n")
        run("fix", "second", "thing")
        expect(git(main, "rev-parse", "main")).not_to eq(git(origin, "rev-parse", "main"))
      end

      it "does not fast-forward past a staged file" do
        File.write(File.join(main, "staged.txt"), "staged\n")
        git(main, "add", "staged.txt")
        run("fix", "second", "thing")
        expect(git(main, "rev-parse", "main")).not_to eq(git(origin, "rev-parse", "main"))
      end

      it "prints the reason" do
        File.write(File.join(main, "tracked.txt"), "edited\n")
        expect(run("fix", "second", "thing").err).to include("not pulling: the primary checkout has uncommitted changes")
      end
    end

    context "when origin is unreachable" do
      before { git(main, "remote", "set-url", "origin", File.join(root, "gone.git")) }

      it "prints exactly one fetch warning" do
        expect(result.err.scan("could not fetch origin").size).to eq(1)
      end

      it "prints no fast-forward warning" do
        expect(result.err).not_to include("could not fast-forward")
      end
    end

    context "when the pull cannot fast-forward" do
      before do
        File.write(File.join(main, "local.txt"), "local\n")
        git(main, "add", "-A")
        git(main, "commit", "-qm", "diverge")
      end

      it "says so and prints the path", :aggregate_failures do
        expect(result.err).to match(/could not fast-forward main: (?!hint:).+/)
        expect(result.out).to eq("#{worktree}\n")
      end
    end

    context "when the fetch fails" do
      before { git(main, "remote", "set-url", "origin", File.join(root, "gone.git")) }

      it "says the base may be stale and prints the path", :aggregate_failures do
        expect(result.err).to match(/could not fetch origin.*gone\.git.*may be stale/m)
        expect(result.out).to eq("#{worktree}\n")
      end
    end
  end

  describe "--branch" do
    let(:options) { %w[--branch alan/login-repair] }
    let(:words) { [] }

    its(:out) { is_expected.to eq("#{File.join(main, ".worktrees", "login-repair")}\n") }

    it "creates that branch" do
      result
      expect(branches).to include("alan/login-repair")
    end

    context "with extra slashes" do
      let(:options) { %w[--branch alan/feat/login] }

      its(:out) { is_expected.to eq("#{File.join(main, ".worktrees", "feat-login")}\n") }
    end
  end

  describe "arguments it rejects" do
    context "with words that make a name over 50 characters" do
      let(:words) { %w[a very long description of the work that goes well past the limit of fifty] }

      it "exits 1, says 'could not derive a branch name'", :aggregate_failures do
        expect(result.err).to include('could not derive a branch name')
        expect(result.exitstatus).to eq(1)
      end
    end

    context "with no words" do
      let(:words) { [] }

      its(:exitstatus) { is_expected.to eq(64) }
      its(:out) { is_expected.to eq("") }
      its(:err) { is_expected.to include("create-worktree: cut a new git worktree") }
    end

    context "with an unknown option" do
      let(:options) { %w[--bogus] }

      its(:exitstatus) { is_expected.to eq(64) }
      its(:out) { is_expected.to eq("") }
      its(:err) { is_expected.to include("unknown argument: --bogus") }
    end

    context "with --base and no value" do
      let(:options) { %w[--base] }
      let(:words) { [] }

      its(:exitstatus) { is_expected.to eq(64) }
      its(:out) { is_expected.to eq("") }
    end

    context "with --help" do
      let(:options) { %w[--help] }
      let(:words) { [] }

      its(:exitstatus) { is_expected.to eq(0) }
      its(:out) { is_expected.to include("create-worktree: cut a new git worktree") }

      it "leaves the copyright line out of the help" do
        expect(result.out).not_to include("© 2026")
      end
    end
  end

  describe ".gitignore" do
    context "when it lacks .worktrees/" do
      before { result }

      it "gains .worktrees/ once, with a comment, does not commit it", :aggregate_failures do
        expect(File.read(gitignore)).to eq(".env\n# Git worktrees made by create-worktree\n.worktrees/\n")
        expect(git(main, "status", "--porcelain")).to include(".gitignore")
      end

      it "says the change must be committed" do
        expect(result.err).to include("commit that .gitignore change")
      end

      it "is not duplicated by a second run" do
        run("fix", "other", "thing")
        expect(File.read(gitignore).scan(".worktrees/").size).to eq(1)
      end
    end

    context "when the file lacks a final newline" do
      before do
        File.write(gitignore, ".env")
        result
      end

      it "starts the comment on a new line" do
        expect(File.read(gitignore)).to start_with(".env\n# Git worktrees")
      end
    end

    context "when the project already ignores .worktrees/" do
      before { File.write(gitignore, ".env\n.worktrees/\n") }

      it "leaves .gitignore byte-identical" do
        expect { result }.not_to(change { File.binread(gitignore) })
      end

      its(:err) { is_expected.not_to include("commit that .gitignore change") }
    end

    context "when a later negation undoes the ignore" do
      before do
        File.write(gitignore, ".env\n.worktrees/\n!.worktrees/\n")
        result
      end

      it "appends the block" do
        expect(File.read(gitignore)).to end_with("!.worktrees/\n# Git worktrees made by create-worktree\n.worktrees/\n")
      end
    end

    context "when a committed pattern already covers it" do
      before do
        File.write(gitignore, ".env\n/.worktrees\n")
        git(main, "commit", "-qam", "ignore worktrees")
      end

      it "leaves .gitignore alone" do
        expect { result }.not_to(change { File.binread(gitignore) })
      end
    end

    context "when only .git/info/exclude ignores it" do
      before do
        File.write(File.join(main, ".git", "info", "exclude"), ".worktrees/\n")
        result
      end

      it "still writes the project .gitignore" do
        expect(File.read(gitignore)).to include(".worktrees/")
      end
    end

    context "when only the global excludes file ignores it" do
      let(:git_config_global) { File.join(root, "global.gitconfig") }
      let(:global_excludes) { File.join(root, "global.excludes") }

      before do
        File.write(global_excludes, ".worktrees/\n")
        File.write(git_config_global, "[core]\n\texcludesFile = #{global_excludes}\n")
        result
      end

      it "still writes the project .gitignore" do
        expect(File.read(gitignore)).to include(".worktrees/")
      end
    end

    context "when there is no .gitignore" do
      before do
        git(main, "rm", "-q", ".gitignore")
        git(main, "commit", "-qm", "drop gitignore")
        result
      end

      it "creates one holding .worktrees/" do
        expect(File.read(gitignore)).to eq("# Git worktrees made by create-worktree\n.worktrees/\n")
      end
    end
  end

  describe "--dry-run" do
    let(:options) { %w[-n] }

    before { push_from_another_clone }

    it "says 'alan/fix-login-bug'", :aggregate_failures do
      expect(result.out).to eq("")
      expect(result.err).to include("alan/fix-login-bug", worktree, "origin/main", "would add .worktrees/", "would fetch origin and fast-forward main")
    end

    it "changes no file, branch, remote ref or FETCH_HEAD" do
      expect { result }.not_to(change { snapshot })
    end

    context "when the primary is dirty" do
      before { File.write(File.join(main, "scratch.txt"), "wip\n") }

      its(:err) { is_expected.to include("would fetch origin (not fast-forwarding: the primary checkout has uncommitted changes)") }
    end

    context "with --quiet" do
      let(:options) { %w[-n -q] }

      its(:err) { is_expected.to include("alan/fix-login-bug") }
    end
  end

  describe "refusals" do
    context "when the branch exists" do
      before { git(main, "branch", "alan/fix-login-bug") }

      it "exits 1, says 'branch already exists'", :aggregate_failures do
        expect(result.err).to include('branch already exists')
        expect(result.exitstatus).to eq(1)
      end

      it "changes nothing" do
        expect { result }.not_to(change { project_state })
      end
    end

    context "when the path exists" do
      before { FileUtils.mkdir_p(worktree) }

      it "exits 1, says 'path already exists'", :aggregate_failures do
        expect(result.err).to include('path already exists')
        expect(result.exitstatus).to eq(1)
      end

      it "creates no branch" do
        result
        expect(branches).not_to include("alan/fix-login-bug")
      end
    end

    context "when the primary is a bare repository" do
      let(:bare) { File.join(File.realpath(root), "bare.git") }
      let(:chdir) { File.join(root, "from-bare") }

      before do
        git(root, "clone", "-q", "--bare", origin, bare)
        git(bare, "worktree", "add", "-q", chdir, "main")
      end

      its(:err) { is_expected.to include('bare repository') }
      its(:exitstatus) { is_expected.to eq(1) }

      it "writes nothing inside the git directory" do
        result
        expect(Dir.children(bare)).not_to include(".gitignore", ".worktrees")
      end
    end
  end

  describe "seeding" do
    it "copies an ignored .env through setup-worktree" do
      result
      expect(File.read(File.join(worktree, ".env"))).to eq("SECRET=from-main\n")
    end

    context "with --no-setup" do
      let(:options) { %w[--no-setup] }

      its(:out) { is_expected.to eq("#{worktree}\n") }

      it "skips the seeding" do
        result
        expect(File).not_to exist(File.join(worktree, ".env"))
      end
    end

    context "when the worktree has an .envrc and direnv is not on PATH" do
      before do
        File.write(File.join(main, ".envrc"), "export A=1\n")
        git(main, "add", ".envrc")
        git(main, "commit", "-qm", "envrc")
        git(main, "push", "-q", "origin", default_branch)
      end

      it "warns that the .envrc is not loaded" do
        out, err, = Open3.capture3(git_env.merge("PATH" => "/usr/bin:/bin"), script, *words, chdir: main)
        expect([out, err]).to match([a_string_including(worktree), /direnv is not installed/])
      end
    end
  end

  describe "a failing post-checkout hook" do
    before do
      hook = File.join(main, ".git", "hooks", "post-checkout")
      File.write(hook, "#!/bin/sh\necho hook-says-no >&2\nexit 1\n")
      File.chmod(0o755, hook)
    end

    it "exits 0, says 'post-checkout hook failed'", :aggregate_failures do
      expect(result.exitstatus).to eq(0)
      expect(result.out).to eq("#{worktree}\n")
      expect(result.err).to include('post-checkout hook failed')
    end

    it "still seeds the worktree" do
      result
      expect(File.read(File.join(worktree, ".env"))).to eq("SECRET=from-main\n")
    end
  end

  describe "--quiet" do
    let(:options) { %w[-q] }

    before { File.write(gitignore, ".env\n.worktrees/\n") }

    it "prints the path", :aggregate_failures do
      expect(result.err).to eq("")
      expect(result.out).to eq("#{worktree}\n")
    end
  end

  context "when origin/HEAD is not set" do
    let(:seed_options) { { set_head: false } }

    its(:out) { is_expected.to eq("#{worktree}\n") }

    context "with a master-only origin" do
      let(:default_branch) { "master" }

      its(:out) { is_expected.to eq("#{worktree}\n") }
    end

    context "with an unconventional default and a local main ahead of it" do
      let(:default_branch) { "trunk" }

      before do
        git(main, "branch", "main")
        File.write(File.join(main, "local-main.txt"), "x\n")
      end

      it "asks the remote for its default and cuts from it" do
        result
        expect(File).to exist(File.join(worktree, "tracked.txt"))
      end

      it "does not cut from the local main" do
        result
        expect(git(worktree, "rev-parse", "HEAD")).to eq(git(main, "rev-parse", "origin/trunk"))
      end
    end

    context "with an unreachable origin and no origin/HEAD, main or master" do
      let(:default_branch) { "trunk" }

      before do
        git(main, "branch", "main")
        git(main, "remote", "set-url", "origin", File.join(root, "gone.git"))
      end

      its(:err) { is_expected.to include("pass --base REF") }
      its(:exitstatus) { is_expected.to eq(1) }
    end
  end

  context "when the remote renamed its default branch from master to main" do
    let(:default_branch) { "master" }

    before do
      other = File.join(root, "renamer")
      git(root, "clone", "-q", origin, other)
      git(other, "checkout", "-q", "-b", "main")
      File.write(File.join(other, "main-only.txt"), "main\n")
      git(other, "add", "-A")
      git(other, "commit", "-qm", "main")
      git(other, "push", "-q", "origin", "main")
      git(origin, "symbolic-ref", "HEAD", "refs/heads/main")
      git(origin, "branch", "-q", "-D", "master")
    end

    its(:out) { is_expected.to eq("#{worktree}\n") }

    it "cuts from the new default branch, not the deleted master" do
      result
      expect(File).to exist(File.join(worktree, "main-only.txt"))
    end
  end

  context "without an origin remote" do
    let(:with_origin) { false }

    it "says 'no origin remote', prints the path", :aggregate_failures do
      expect(result.out).to eq("#{worktree}\n")
      expect(result.err).to include("no origin remote")
    end

    context "when the default is trunk and the primary is on a feature branch" do
      let(:local_default) { "trunk" }

      before do
        git(main, "checkout", "-q", "-b", "feature/wip")
        File.write(File.join(main, "wip.txt"), "wip\n")
        git(main, "add", "-A")
        git(main, "commit", "-qm", "wip")
      end

      its(:err) { is_expected.to include("pass --base REF") }
      its(:exitstatus) { is_expected.to eq(1) }
      its(:out) { is_expected.to eq("") }
    end

    context "with --dry-run" do
      let(:options) { %w[-n] }

      its(:err) { is_expected.to match(/base\s+main/) }
    end
  end
end
