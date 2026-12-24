# frozen_string_literal: true

require "digest"
require "stringio"
require "tty-prompt"
require_relative "checkout/profile_repository"

# Taking everything dota installed off a machine, on a real home made by the
# real copy and link steps, with the profile pushed to a bare repository on disk.
RSpec.describe Dot::Agent::Removal do
  subject(:removal) { described_class.new(paths:, reporter:, prompt:, runner:).call(yes:, dry_run:) }

  include_context "with a hermetic git"

  let(:home) { File.realpath(root).then { File.join(it, "home") } }
  let(:paths) do
    Dot::Agent::Paths.new(resources: File.join(root, "gem", "resources"), work: File.join(home, ".local/share/dot-agent"),
                          agents: at(".agents"), claude: at(".claude"), home:)
  end
  let(:profile) { paths.profile }
  let(:err) { StringIO.new }
  let(:output) { err.string }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:quiet) { Dot::Agent::Reporter.new(err: StringIO.new, color: false) }
  let(:prompt) { nil }
  let(:runner) { Dot::Agent::Sources::Runner.new }
  let(:yes) { true }
  let(:dry_run) { false }

  before do
    { at(".claude/settings.json") => "{}\n",
      File.join(paths.resources, "config/AGENTS.md") => "# instructions\n",
      File.join(paths.resources, "bin/setup-worktree") => "#!/bin/sh\n",
      File.join(paths.skills, "tidy/SKILL.md") => "tidy\n",
      File.join(paths.skills, "tidy/scripts/run.sh") => "run\n",
      File.join(profile, ".dot-agent.yml") => "schema_version: 1\ntype: personal-profile\n",
      File.join(profile, ".gitignore") => ".env*\n.DS_Store\nconfig/configuration.schema.json\n",
      File.join(profile, "config/configuration.yml") => "sources: []\n",
      File.join(profile, "config/configuration.schema.json") => "{}\n",
      File.join(profile, "context/about.md") => "# about\n" }.each { |path, body| write(path, body) }
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.git(root, "init", "--quiet", "--bare", File.join(root, "profile.git"))
    HermeticGit.git(profile, "remote", "add", "origin", File.join(root, "profile.git"))
    install
    publish
  end

  # @param relative [String]
  # @return [String] the path below the scratch home
  def at(relative) = File.join(home, relative)

  # @param path [String]
  # @param body [String]
  # @return [void]
  def write(path, body)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
  end

  # @param dir [String] becomes a git repository with one committed skill
  # @return [void]
  def embed(dir)
    write(File.join(dir, "SKILL.md"), "cloned\n")
    HermeticGit.git(dir, "init", "--quiet")
    HermeticGit.commit_all(dir, "Start")
  end

  # What a kill during the first install leaves: copies, and no record yet of what they are.
  describe "after a first install that was killed while it copied" do
    let(:pending) { File.join(paths.staging, "copying.json") }

    before do
      File.delete(at(".agents/.dot-agent-installed.csv"))
      write(at(".agents/skills/edited/SKILL.md"), "edited since\n")
      write(pending, JSON.generate("skills/tidy" => Dot::Agent::SafePath.content_fingerprint(at(".agents/skills/tidy")), "skills/edited" => "dir:0"))
    end

    describe "in a dry run" do
      let(:dry_run) { true }

      it "lists what was copied, and changes nothing", :aggregate_failures do
        removal
        expect(output).to include("~/.agents/skills/tidy (2 files)")
        expect([at(".agents/skills/tidy"), pending].all? { File.exist?(it) }).to be(true)
      end
    end

    it "removes what was copied, and keeps what is not as it was", :aggregate_failures do
      removal
      expect(File).not_to exist(at(".agents/skills/tidy"))
      expect(File.read(at(".agents/skills/edited/SKILL.md"))).to eq("edited since\n")
      expect(File).not_to exist(pending)
    end
  end

  # @return [void]
  def install
    Dot::Agent::Copier.new(paths:, reporter: quiet).call
    Dot::Agent::Linker.new(paths:, reporter: quiet).call
  end

  # @return [void]
  def publish
    HermeticGit.commit_all(profile)
    HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD")
  end

  # @return [Array<String>] every file and link in the home, but for the work directory and what a fetch writes
  def tree
    Dir.glob("**/*", File::FNM_DOTMATCH, base: home).reject { File.directory?(at(it)) && !File.symlink?(at(it)) }
       .reject { it.start_with?(".local/") || it.match?(%r{/\.git/(objects|(logs/)?refs/remotes)/}) }.sort
  end

  # @return [Exception, nil]
  def attempt
    removal
    nil
  rescue Dot::Agent::Error, Interrupt => e
    e
  end

  describe "a work directory with backups of a purge" do
    before do
      write(File.join(paths.work, "purge-backup/2026-12-21T100000/.claude/skills/mine/SKILL.md"), "mine\n")
      removal
    end

    it("does not call it useless") { expect(output).to include("your own skills are in").and(satisfy { !it.include?("nothing needs it any more") }) }
  end

  describe "a home nobody touched since the install" do
    before { removal }

    it "keeps only what dota never installed, leaves no empty ~/.agents, leaves the remote repository", :aggregate_failures do
      expect(tree).to eq(%w[.claude/settings.json])
      expect(File).not_to exist(paths.agents)
      expect(HermeticGit.git(File.join(root, "profile.git"), "log", "--format=%s", "main")).to eq("seed\n")
      # leaves the work directory, and says so
      expect([File.directory?(paths.work), output]).to match([true, include(paths.work)])
      # says what it removed
      expect(output).to include("removed 5 files and 10 links")
      expect(output).to include("removed the profile")
      # lists all of it first
      expect(output).to include("~/.agents/AGENTS.md", "~/.agents/skills/tidy (2 files)", "~/.claude/CLAUDE.md", "~/.config/dot-agent/profile")
      expect(output.index("~/.agents/skills/tidy")).to be < output.index("removed 5 files")
    end
  end

  describe "what somebody edited or added" do
    before do
      File.write(at(".agents/skills/tidy/SKILL.md"), "mine\n")
      write(at(".agents/skills/mine/SKILL.md"), "mine\n")
      write(at(".agents/skills/tidy/notes/a.md"), "mine\n")
      FileUtils.mkdir_p(at(".agents/skills/tidy/drafts"))
      File.delete(at(".codex/AGENTS.md"))
      File.symlink("../elsewhere.md", at(".codex/AGENTS.md"))
      removal
    end

    it "stays, is reported once, is reported, takes the folders left empty, but not one somebody made", :aggregate_failures do
      expect(tree).to eq(%w[.agents/skills/mine/SKILL.md .agents/skills/tidy/SKILL.md .agents/skills/tidy/notes/a.md
                            .claude/settings.json .codex/AGENTS.md].unshift(".agents/.dot-agent-installed.csv"))
      expect(output.scan("~/.codex/AGENTS.md kept").size).to eq(1)
      expect(output).to include("~/.agents/skills/tidy/SKILL.md kept: changed since dota installed it", "~/.agents/skills/tidy/notes/a.md kept: dota did not install it", "~/.codex/AGENTS.md kept: changed")
      expect(Dir.children(at(".agents/skills/tidy")).sort).to eq(%w[SKILL.md drafts notes])
      # says ~/.agents still holds something
      expect(output).to include("#{paths.agents} still holds files")
      # is all the record still has
      expect(File.read(at(".agents/.dot-agent-installed.csv")))
        .to eq("path,kind,sha256,target,written_by\n.agents/skills/tidy/SKILL.md,file,#{Digest::SHA256.hexdigest("tidy\n")},,dota\n.codex/AGENTS.md,link,,../.agents/AGENTS.md,\n")
      # still removes the profile
      expect(File).not_to exist(profile)
    end
  end

  describe "a file that a link took the place of" do
    before do
      File.delete(at(".gemini/AGENTS.md"))
      File.write(at(".gemini/AGENTS.md"), "mine\n")
      install
      publish
      removal
    end

    let(:backup) { Dir.glob(at(".gemini/AGENTS.md.backup.on.*")).first }

    it "loses the link, stays under its dated name, and is named", :aggregate_failures do
      expect(File).not_to be_symlink(at(".gemini/AGENTS.md"))
      expect([File.read(backup), output]).to match(["mine\n", include("#{backup} is a file of yours")])
    end
  end

  describe "a dry run" do
    let(:dry_run) { true }
    let(:yes) { false }

    it("changes nothing") { expect { removal }.not_to(change { tree }) }

    it "lists what a run would remove" do
      removal
      expect(output).to include("~/.agents/skills/tidy (2 files)", "dry run: nothing was removed, and origin was not asked")
    end

    describe "with no network" do
      before { FileUtils.rm_rf(File.join(root, "profile.git")) }

      it { expect(attempt).to be_nil }
    end

    describe "of a profile with a file git ignores" do
      before { File.write(File.join(profile, ".env"), "TOKEN=x\n") }

      it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /\.env/) }
    end
  end

  describe "the question" do
    let(:yes) { false }
    let(:prompt) { instance_double(TTY::Prompt, yes?: answer) }
    let(:answer) { true }

    it "is asked once, with No as the default" do
      removal
      expect(prompt).to have_received(:yes?).once.with("Remove all of this?", default: false)
    end

    it { expect { removal }.to change { File.exist?(profile) }.to(false) }

    describe "when the answer is no" do
      let(:answer) { false }

      it { expect { removal }.not_to(change { tree }) }
      it { expect(attempt).to be_nil }
    end

    describe "when it is cancelled" do
      before { allow(prompt).to receive(:yes?).and_raise(TTY::Reader::InputInterrupt) }

      it { expect { attempt }.not_to(change { tree }) }
      it { expect(attempt).to be_a(Interrupt) }
    end

    describe "when -y is given" do
      let(:yes) { true }

      it "is not asked" do
        removal
        expect(prompt).not_to have_received(:yes?)
      end
    end

    describe "when there is no terminal" do
      let(:prompt) { nil }

      it { expect { removal }.to raise_error(Dot::Agent::UsageError, /-y/) }
      it { expect { attempt }.not_to(change { tree }) }
    end

    describe "when an edited file is put back while it waits" do
      before do
        File.write(at(".agents/AGENTS.md"), "mine\n")
        allow(prompt).to receive(:yes?) { File.write(at(".agents/AGENTS.md"), "# instructions\n") }
        removal
      end

      it("keeps it, as the list said") { expect(File).to exist(at(".agents/AGENTS.md")) }
    end

    # Between the list and the answer there is all the time in the world.
    describe "when a file is edited while it waits" do
      before do
        allow(prompt).to receive(:yes?) { File.write(at(".agents/AGENTS.md"), "mine\n") }
        removal
      end

      it "keeps the edit", :aggregate_failures do
        expect(File.read(at(".agents/AGENTS.md"))).to eq("mine\n")
        expect(output).to include("~/.agents/AGENTS.md kept: changed")
      end
    end

    describe "when the profile is edited while it waits" do
      before { allow(prompt).to receive(:yes?) { write(File.join(profile, "context/new.md"), "mine\n") } }

      it { expect(attempt).to be_a(Dot::Agent::ConfigError).and have_attributes(message: /dota local commit/) }

      it "keeps the profile" do
        attempt
        expect(File.read(File.join(profile, "context/new.md"))).to eq("mine\n")
      end
    end
  end

  # A skills-only install makes ~/.agents/plugins too, and puts nothing in it.
  describe "what the install made besides files" do
    before do
      FileUtils.mkdir_p(at(".agents/plugins"))
      FileUtils.mkdir_p(at(".agents/skills/.tidy.dot-agent-999999999-replaced"))
      removal
    end

    it "goes too", :aggregate_failures do
      expect(File).not_to exist(paths.agents)
      expect(output).not_to include("still holds")
    end
  end

  # The profile may be the only copy of what it holds.
  describe "a profile that holds work its remote does not" do
    # name => [what makes it so, what the refusal says]
    {
      "an uncommitted edit" => [->(dir) { File.write(File.join(dir, "context/about.md"), "new\n") }, /dota local commit/],
      "a new file" => [->(dir) { File.write(File.join(dir, "new.md"), "new\n") }, /dota local commit/],
      "a new file git is told not to show" => [lambda { |dir|
        HermeticGit.git(dir, "config", "status.showUntrackedFiles", "no")
        File.write(File.join(dir, "new.md"), "new\n")
      }, /dota local commit/],
      "an unpushed commit" => [->(dir) { HermeticGit.commit_all(dir, "more") }, /dota local push/],
      "a commit on another branch" => [lambda { |dir|
        HermeticGit.git(dir, "checkout", "--quiet", "-b", "idea")
        HermeticGit.commit_all(dir, "idea")
        HermeticGit.git(dir, "checkout", "--quiet", "main")
      }, /log --all --not --remotes=origin/],
      "a stash" => [lambda { |dir|
        File.write(File.join(dir, "context/about.md"), "new\n")
        HermeticGit.git(dir, "stash", "--quiet")
      }, /stash/],
      "an ignored file" => [->(dir) { File.write(File.join(dir, ".env"), "TOKEN=x\n") }, /git ignores \.env: move it out of the profile/],
      "a skill that is a repository of its own" => [lambda { |dir|
        embed(File.join(dir, "src/skills/cloned"))
        HermeticGit.commit_all(dir, "Add a skill")
        HermeticGit.git(dir, "push", "--quiet", "origin", "HEAD")
      }, %r{src/skills/cloned/ is a git repository of its own: push it}],
      "a submodule the profile declares" => [lambda { |dir|
        embed(File.join(dir, "src/skills/cloned"))
        write(File.join(dir, ".gitmodules"), "[submodule \"cloned\"]\n\tpath = src/skills/cloned\n\turl = ./cloned\n")
        HermeticGit.commit_all(dir, "Add a submodule")
        HermeticGit.git(dir, "push", "--quiet", "origin", "HEAD")
      }, %r{src/skills/cloned/ is a git repository of its own: push it}],
      "a submodule's commits after the submodule is gone" => [lambda { |dir|
        embed(File.join(dir, ".git/modules/cloned"))
      }, %r{\.git/modules}],
      "one whose folder is hidden" => [->(dir) { embed(File.join(dir, ".git/modules/.hidden")) }, %r{\.git/modules}],
      "a tag with a message" => [->(dir) { HermeticGit.git(dir, "tag", "-a", "v1", "-m", "only here") }, /tags that origin does not: v1\. .*push origin --tags/],
      "a tag origin has with another message" => [lambda { |dir|
        HermeticGit.git(dir, "tag", "-a", "v1", "-m", "first")
        HermeticGit.git(dir, "push", "--quiet", "origin", "v1")
        HermeticGit.git(dir, "tag", "-f", "-a", "v1", "-m", "second")
      }, /tags that origin does not: v1/],
      "a submodule's commits its remote does not have" => [lambda { |dir|
        embed(File.join(root, "upstream"))
        HermeticGit.git(dir, "-c", "protocol.file.allow=always", "submodule", "--quiet", "add", File.join(root, "upstream"), "src/cloned")
        publish
        HermeticGit.commit_all(File.join(dir, "src/cloned"), "Only here")
        HermeticGit.commit_all(dir, "Follow it")
        HermeticGit.git(dir, "push", "--quiet", "origin", "HEAD")
      }, %r{\.git/modules}],
      "a note" => [->(dir) { HermeticGit.git(dir, "notes", "add", "-m", "only here") }, /a note or a stash that origin does not/],
      "a git hook" => [->(dir) { write(File.join(dir, ".git/hooks/pre-commit"), "#!/bin/sh\n") }, %r{git hooks, which no clone has: \.git/hooks/pre-commit}],
      "a git hook that is a link" => [lambda { |dir|
        FileUtils.mkdir_p(File.join(dir, ".git/hooks"))
        File.symlink("/nowhere", File.join(dir, ".git/hooks/post-merge"))
      }, %r{\.git/hooks/post-merge}],
      "a folder called .DS_Store" => [->(dir) { write(File.join(dir, ".DS_Store/diary.md"), "only here\n") }, %r{\.DS_Store/diary\.md}],
      "commits on the detached HEAD of another worktree" => [lambda { |dir|
        HermeticGit.git(dir, "worktree", "add", "--quiet", "--detach", File.join(root, "tree"))
        HermeticGit.commit_all(File.join(root, "tree"), "Only here")
      }, /git worktree list/],
      "another worktree" => [->(dir) { HermeticGit.git(dir, "worktree", "add", "--quiet", "--detach", File.join(root, "tree")) }, /git worktree list/],
      "text a clean filter keeps out of the commit" => [lambda { |dir|
        HermeticGit.git(dir, "config", "filter.strip.clean", "sed s/token=.*/token=REDACTED/")
        write(File.join(dir, ".gitattributes"), "context/about.md filter=strip\n")
        write(File.join(dir, "context/about.md"), "token=ONLYHERE\n")
        publish
      }, %r{text on disk of context/about\.md is not the text that is committed.*leave the file where it is}],
      "text an ident attribute keeps out of the commit" => [lambda { |dir|
        write(File.join(dir, ".gitattributes"), "context/about.md ident\n")
        write(File.join(dir, "context/about.md"), "$Id: only here $\n")
        publish
      }, %r{text on disk of context/about\.md is not the text that is committed.*leave the file where it is}],
      "a file nobody may read" => [lambda { |dir|
        write(File.join(dir, ".env"), "TOKEN=x\n")
        File.chmod(0o000, File.join(dir, ".env"))
      }, /\.env/],
      "an origin that was rewritten" => [lambda { |dir|
        HermeticGit.git(File.join(root, "profile.git"), "update-ref", "-d", "refs/heads/main")
        embed(File.join(root, "other"))
        HermeticGit.git(File.join(root, "other"), "push", "--quiet", File.join(root, "profile.git"), "HEAD:refs/heads/main")
        HermeticGit.git(dir, "rev-parse", "origin/main")
      }, /commits that origin does not/],
      "an origin that was emptied" => [->(_) { HermeticGit.git(File.join(root, "profile.git"), "update-ref", "-d", "refs/heads/main") }, /commits that origin does not/],
      "a new, empty origin" => [lambda { |dir|
        HermeticGit.git(root, "init", "--quiet", "--bare", File.join(root, "new.git"))
        HermeticGit.git(dir, "remote", "set-url", "origin", File.join(root, "new.git"))
      }, /commits that origin does not/],
      "an origin that is gone" => [->(_) { FileUtils.rm_rf(File.join(root, "profile.git")) }, /could not reach the origin of/],
      "an origin that is the profile" => [->(dir) { HermeticGit.git(dir, "remote", "set-url", "origin", ".") }, /origin that is inside it/],
      "a repository that is not added" => [->(dir) { embed(File.join(dir, "src/skills/cloned")) }, %r{not committed: src/skills/cloned/}],
      "a history of its own around files the profile has" => [lambda { |dir|
        write(File.join(dir, "src/skills/kept/SKILL.md"), "kept\n")
        HermeticGit.commit_all(dir, "Add a skill")
        HermeticGit.git(dir, "push", "--quiet", "origin", "HEAD")
        HermeticGit.git(File.join(dir, "src/skills/kept"), "init", "--quiet")
      }, %r{src/skills/kept/ is a git repository of its own: push it}],
      "an edited file marked skip-worktree" => [lambda { |dir|
        HermeticGit.git(dir, "update-index", "--skip-worktree", "context/about.md")
        File.write(File.join(dir, "context/about.md"), "new\n")
      }, %r{text on disk of context/about\.md is not the text that is committed.*leave the file where it is}],
      "an edited file marked assume-unchanged" => [lambda { |dir|
        HermeticGit.git(dir, "update-index", "--assume-unchanged", "context/about.md")
        File.write(File.join(dir, "context/about.md"), "new\n")
      }, %r{text on disk of context/about\.md is not the text that is committed.*leave the file where it is}],
      "no remote" => [->(dir) { HermeticGit.git(dir, "remote", "remove", "origin") }, /no origin/],
      "no repository" => [->(dir) { FileUtils.rm_rf(File.join(dir, ".git")) }, /nothing was removed: git could not find the repository/],
      "a broken repository" => [->(dir) { File.delete(File.join(dir, ".git/HEAD")) }, /nothing was removed: git could not find the repository/]
    }.each do |what, (change, message)|
      describe "for #{what}" do
        before { instance_exec(profile, &change) }

        it { expect { removal }.to raise_error(Dot::Agent::ConfigError, message) }
        it { expect { attempt }.not_to(change { tree }) }
      end
    end

    describe "when the home directory is a repository of its own" do
      before do
        FileUtils.rm_rf(File.join(profile, ".git"))
        HermeticGit.git(home, "init", "--quiet")
      end

      it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /not a git repository/) }
    end

    describe "when GIT_DIR names another repository" do
      before do
        File.write(File.join(profile, "new.md"), "new\n")
        ENV["GIT_DIR"] = File.join(root, "profile.git")
      end

      it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /dota local commit/) }
    end
  end

  # The flags the check needs came with 2.29. Only the version is made up here.
  describe "git" do
    let(:runner) do
      Class.new(Dot::Agent::Sources::Runner) do
        define_method(:version) { @version }
        define_method(:says) { |version| tap { @version = version } }
        define_method(:capture) { |*argv, **options| argv == %w[git version] ? [version, "", nil] : super(*argv, **options) }
      end.new.says(version)
    end

    ["git version 2.28.1", "git version 1.9", "git version 2.9.5 (Apple Git-81)", "something else"].each do |text|
      describe "that says #{text}" do
        let(:version) { text }

        it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /nothing was removed: git 2\.29 or newer is needed/) }
        it { expect { attempt }.not_to(change { tree }) }
      end
    end

    ["git version 2.29.0", "git version 2.39.5 (Apple Git-154)", "git version 3.0"].each do |text|
      describe "that says #{text}" do
        let(:version) { text }

        it { expect { removal }.to change { File.exist?(profile) }.to(false) }
      end
    end
  end

  # As git-crypt and its like do: the commit is unreadable, the disk is not.
  describe "a file a filter of the person's own configuration decrypts" do
    let(:copies) { [] }
    let(:runner) do
      seen = copies
      beside = File.dirname(profile)
      Class.new(Dot::Agent::Sources::Runner) do
        define_method(:capture) do |*argv, **options|
          super(*argv, **options).tap do
            scratch = Dir.glob(File.join(beside, ".profile.dot-agent-#{Process.pid}"))
            seen.concat(scratch.map { |dir| [File.stat(dir).mode & 0o777, Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).grep_v(/\A\.(git|\z)/)] })
          end
        end
      end.new
    end

    before do
      write(File.join(root, "gitconfig"), "[filter \"rot\"]\n\tclean = tr a-z n-za-m\n\tsmudge = tr a-z n-za-m\n")
      ENV["GIT_CONFIG_GLOBAL"] = File.join(root, "gitconfig")
      write(File.join(profile, ".gitattributes"), "context/about.md filter=rot\n")
      write(File.join(profile, "context/about.md"), "secret\n")
      HermeticGit.git(profile, "add", "--all", env: { "GIT_CONFIG_GLOBAL" => File.join(root, "gitconfig") })
      HermeticGit.git(profile, "commit", "--quiet", "-m", "Encrypt")
      HermeticGit.git(profile, "push", "--quiet", "origin", "HEAD")
    end

    it("is committed encrypted") { expect(HermeticGit.git(profile, "show", "HEAD:context/about.md")).to eq("frperg\n") }
    it("does not stop the removal") { expect { removal }.to change { File.exist?(profile) }.to(false) }

    it "is never written to the scratch repository, which is private", :aggregate_failures do
      removal
      expect(copies).not_to be_empty
      expect(copies.uniq).to eq([[0o700, []]])
    end

    it "stops it when the disk has other text" do
      HermeticGit.git(profile, "update-index", "--skip-worktree", "context/about.md")
      write(File.join(profile, "context/about.md"), "other\n")
      expect { removal }.to raise_error(Dot::Agent::ConfigError, %r{context/about\.md})
    end
  end

  # What differs on disk, and holds nothing that would be lost.
  describe "a profile with" do
    {
      "other line endings" => lambda { |dir|
        HermeticGit.git(dir, "config", "core.autocrlf", "true")
        write(File.join(dir, "context/about.md"), "# about\r\n")
        HermeticGit.git(dir, "add", "--all")
      },
      "an $Id$ git has not filled in" => lambda { |dir|
        write(File.join(dir, ".gitattributes"), "context/about.md ident\n")
        write(File.join(dir, "context/about.md"), "$Id$\n")
        publish
      },
      "a link to a commit, and no folder" => lambda { |dir|
        HermeticGit.git(dir, "update-index", "--add", "--cacheinfo", "160000,#{"1" * 40},src/skills/lost")
        FileUtils.mkdir_p(File.join(dir, "src/skills/lost"))
        HermeticGit.git(dir, "commit", "--quiet", "-m", "Link")
        HermeticGit.git(dir, "push", "--quiet", "origin", "HEAD")
      },
      "the hooks git ships as samples" => ->(dir) { write(File.join(dir, ".git/hooks/pre-commit.sample"), "#!/bin/sh\n") },
      "a tag origin has" => lambda { |dir|
        HermeticGit.git(dir, "tag", "-a", "v1", "-m", "first")
        HermeticGit.git(dir, "push", "--quiet", "origin", "v1")
      },
      "a link in it" => lambda { |dir|
        File.symlink("about.md", File.join(dir, "context/me.md"))
        publish
      }
    }.each do |what, change|
      describe what do
        before { instance_exec(profile, &change) }

        it { expect { removal }.to change { File.exist?(profile) }.to(false) }
      end
    end
  end

  describe "ignored files dota or the system made" do
    before do
      write(File.join(profile, "context/.DS_Store"), "x")
      removal
    end

    it { expect(File).not_to exist(profile) }
  end

  # The profile's .gitignore hides them, and anybody who ran it twice has one.
  describe "a configuration `dota configure` moved aside" do
    let(:backup) { "config/configuration.yml.backup.on.2026-12-21-2" }

    before do
      File.write(File.join(profile, ".gitignore"), "config/*.backup.on.*\n", mode: "a")
      publish
      write(File.join(profile, backup), "sources: []\n")
    end

    it "is named in the list, and goes with the profile", :aggregate_failures do
      expect { removal }.to change { File.exist?(profile) }.to(false)
      expect(output).to include("~/.config/dot-agent/profile/#{backup} (an old configuration, saved nowhere else)")
    end

    ["config/api-keys.txt.backup.on.2026-12-21", "config/configuration.yml.backup.on.monday", "context/configuration.yml.backup.on.2026-12-21"].each do |other|
      describe "beside the ignored #{other}" do
        before do
          File.write(File.join(profile, ".gitignore"), "*.backup.on.*\n", mode: "a")
          publish
          write(File.join(profile, other), "mine\n")
        end

        it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /#{Regexp.escape(other)}/) }
      end
    end

    describe "while the question waits" do
      let(:yes) { false }
      let(:prompt) { instance_double(TTY::Prompt) }

      before { allow(prompt).to receive(:yes?) { write(File.join(profile, "config/configuration.yml.backup.on.2026-12-22"), "new\n") } }

      it("stops, since the list did not show it") { expect { removal }.to raise_error(Dot::Agent::ConfigError, /2026-12-22 was made since/) }
    end

    describe "in a profile that is a link to its checkout" do
      before do
        FileUtils.mv(profile, File.join(root, "checkout"))
        File.symlink(File.join(root, "checkout"), profile)
        removal
      end

      it("stays") { expect([File.exist?(File.join(root, "checkout", backup)), output.include?("old configuration")]).to eq([true, false]) }
    end
  end

  describe "a directory that is not a profile" do
    before { File.delete(File.join(profile, ".dot-agent.yml")) }

    it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /not a dot-agent profile/) }
    it { expect { attempt }.not_to(change { tree }) }
  end

  describe "no profile" do
    before { FileUtils.rm_rf(profile) }

    it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /no profile/) }
  end

  describe "a profile that holds the home directory" do
    let(:paths) { super().with(profile: home) }

    it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /holds/) }
    it { expect { attempt }.not_to(change { tree }) }
  end

  describe "a profile that is a link to its checkout" do
    let(:checkout) { File.join(root, "checkout") }

    before do
      FileUtils.mv(profile, checkout)
      File.symlink(checkout, profile)
      removal
    end

    it "removes the link, keeps the checkout", :aggregate_failures do
      expect(File).not_to be_symlink(profile)
      expect(File).to exist(File.join(checkout, "context/about.md"))
      expect(output).to include("#{checkout} is kept")
    end
  end

  describe "a machine with no install record" do
    before do
      File.delete(at(".agents/.dot-agent-installed.csv"))
      removal
    end

    it "removes no installed file", :aggregate_failures do
      expect(File).to exist(at(".agents/skills/tidy/SKILL.md"))
      expect(output).to include("there is no install record in ~/.agents")
      expect(File).not_to exist(profile)
    end
  end

  describe "a record that names what dota did not install" do
    let(:record) { at(".agents/.dot-agent-installed.csv") }
    let(:rows) { "" }

    before do
      write(at(".ssh/id"), "key\n")
      write(at("real/SKILL.md"), "key\n")
      File.symlink("../real", at(".claude/theirs"))
      FileUtils.mkdir_p(at(".codex/skills"))
      File.symlink("../../.agents/skills/tidy", at(".codex/skills/theirs"))
      File.write(record, rows, mode: "a")
    end

    { "by a path that climbs" => ".agents/skills/../../.ssh/id", "by a file outside ~/.agents" => ".ssh/id" }.each do |how, path|
      describe how do
        let(:rows) { "#{path},file,#{Digest::SHA256.hexdigest("key\n")},,dota\n" }

        it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /not an install record/) }
        it { expect { attempt }.not_to(change { tree }) }
      end
    end

    describe "by links that are there, as recorded" do
      let(:rows) { ".claude/theirs,link,,../real,\n.codex/skills/theirs,link,,../../.agents/skills/tidy,\n" }

      before { removal }

      it "removes none of them, removes what it did install", :aggregate_failures do
        expect(tree).to include(".claude/theirs", ".codex/skills/theirs", "real/SKILL.md")
        expect(tree).not_to include(".agents/skills/tidy/SKILL.md")
        expect(output).to include("~/.claude/theirs kept: not a place dota links from")
      end
    end
  end

  describe "a folder of ~/.agents somebody replaced with a link" do
    before do
      FileUtils.mv(at(".agents/skills"), at("my-skills"))
      File.symlink(at("my-skills"), at(".agents/skills"))
      removal
    end

    it "removes nothing through it", :aggregate_failures do
      expect(tree).to include("my-skills/tidy/SKILL.md", ".agents/skills")
      expect(output).to include("~/.agents/skills/tidy/SKILL.md kept: a folder on the way to it is a symbolic link")
    end
  end

  # A folder nobody may write in, so what is in it cannot be deleted.
  describe "a run that cannot finish" do
    subject(:again) { described_class.new(paths:, reporter:, prompt:).call(yes: true) }

    before { File.chmod(0o500, at(".agents/skills/tidy/scripts")) }

    # @return [void]
    def unlock = Dir.glob("**/scripts", File::FNM_DOTMATCH, base: at(".agents")).each { File.chmod(0o700, at(".agents/#{it}")) }

    after { unlock }

    it { expect { again }.to raise_error(Dot::Agent::Error, /run it again/) }

    it "keeps the profile" do
      attempt
      expect(File).to exist(File.join(profile, ".dot-agent.yml"))
    end

    it "can be run again, and then leaves nothing" do
      attempt
      unlock
      again
      expect(tree).to eq(%w[.claude/settings.json])
    end
  end

  # Everything after the last question to origin happens with the profile set aside.
  # The change is made when git is asked for the tags, so git has to be asked.
  describe "a profile that changes when it has been checked for the second time" do
    before { Dot::Agent::Libgit.available = false }

    after { Dot::Agent::Libgit.available = nil }

    let(:change) { -> { write(File.join(profile, "context/late.md"), "late\n") } }
    let(:runner) do
      act = change
      Class.new(Dot::Agent::Sources::Runner) do
        define_method(:capture) do |*argv, **options|
          super(*argv, **options).tap do
            @listings = @listings.to_i + 1 if argv.include?("ls-tree")
            act.call if @listings == 2 && argv.include?("for-each-ref")
          end
        end
      end.new
    end

    it { expect { removal }.to raise_error(Dot::Agent::ConfigError, %r{\.config/dot-agent/profile has changes that are not committed: context/late\.md}) }

    it "is put back, and nothing else is gone", :aggregate_failures do
      attempt
      expect(tree).to include(".config/dot-agent/profile/context/late.md", ".agents/AGENTS.md", ".claude/CLAUDE.md")
      expect(Dir.children(File.dirname(profile))).to eq(%w[profile])
    end

    # Made while the profile is set aside, so putting it back would overwrite it.
    describe "by a new folder in its place" do
      let(:runner) do
        act = change
        place = profile
        Class.new(Dot::Agent::Sources::Runner) do
          define_method(:capture) do |*argv, **options|
            @listings = @listings.to_i + 1 if argv.include?("ls-tree")
            FileUtils.mkdir_p(place) if @listings == 3
            super(*argv, **options).tap { act.call if @listings == 2 && argv.include?("for-each-ref") }
          end
        end.new
      end
      let(:change) { -> { File.write(File.join(profile, ".env"), "late\n") } }
      let(:aside) { File.join(File.dirname(profile), ".profile.dot-agent-checking") }

      it "is left where it is, and says where", :aggregate_failures do
        expect(attempt).to be_a(Dot::Agent::ConfigError)
        expect(output).to include("your profile is now at #{aside}")
        expect(File.read(File.join(aside, ".env"))).to eq("late\n")
        expect(File).to exist(at(".agents/AGENTS.md"))
      end
    end

    describe "by a tag" do
      let(:change) { -> { HermeticGit.git(profile, "tag", "-a", "late", "-m", "late") } }

      it { expect { removal }.to raise_error(Dot::Agent::ConfigError, %r{refs/tags/late was made since}) }
    end
  end

  # A shell whose folder is in the profile goes with it to its hidden name.
  describe "a profile written to while everything else is removed" do
    let(:aside) { File.join(File.dirname(profile), ".profile.dot-agent-checking") }
    let(:late) { "late.md" }
    let(:runner) do
      folder = aside
      name = late
      agents = paths.agents_md
      Class.new(Dot::Agent::Sources::Runner) do
        define_method(:capture) do |*argv, **options|
          File.write(File.join(folder, name), "late\n") if File.directory?(folder) && !File.exist?(agents)
          super(*argv, **options)
        end
      end.new
    end

    it "is kept", :aggregate_failures do
      expect { removal }.to raise_error(Dot::Agent::ConfigError, /everything but the profile was removed, and it is kept: .*late\.md/)
      expect(File.read(File.join(profile, "late.md"))).to eq("late\n")
    end

    describe "by `dota configure`, which moved a configuration aside" do
      let(:late) { "config/configuration.yml.backup.on.2026-12-22" }

      before do
        File.write(File.join(profile, ".gitignore"), "config/*.backup.on.*\n", mode: "a")
        publish
      end

      it "is kept too" do
        expect { removal }.to raise_error(Dot::Agent::ConfigError, /everything but the profile was removed, and it is kept: #{Regexp.escape(late)} was made since/)
      end
    end
  end

  # With git-lfs a new clone downloads the text, and only the real origin knows whether it has it.
  describe "a file git-lfs keeps" do
    before do
      write(File.join(root, "gitconfig"), <<~CONFIG)
        [filter "lfs"]
        \tclean = "cat > /dev/null; echo pointer"
        \tsmudge = "cat > /dev/null; test -n \\"$GIT_LFS_SKIP_SMUDGE\\" && echo pointer || echo text"
      CONFIG
      ENV["GIT_CONFIG_GLOBAL"] = File.join(root, "gitconfig")
      write(File.join(profile, ".gitattributes"), "context/about.md filter=lfs\n")
      write(File.join(profile, "context/about.md"), "text\n")
      HermeticGit.git(profile, "add", "--all", env: { "GIT_CONFIG_GLOBAL" => File.join(root, "gitconfig") })
      HermeticGit.git(profile, "commit", "--quiet", "-m", "Track")
      HermeticGit.git(profile, "push", "--quiet", "origin", "HEAD")
    end

    it "stops the removal, wherever git-lfs would find it, and says how to save the text", :aggregate_failures do
      expect(attempt.message).to include("git-lfs keeps the content of context/about.md", "dota cannot tell whether origin has it",
                                         "git -C #{profile} lfs push --all origin`, then delete the profile by hand")
      expect(attempt.message).not_to include("move it out")
    end

    it "is told apart from an ignored one", :aggregate_failures do
      write(File.join(profile, ".env"), "TOKEN=x\n")
      expect(attempt.message).to include("git-lfs keeps the content of context/about.md", "git ignores .env: move it out")
    end
  end

  describe "an install that runs at the same time" do
    let(:yes) { false }
    let(:prompt) { instance_double(TTY::Prompt) }

    describe "before the profile is set aside" do
      before do
        allow(prompt).to receive(:yes?) do
          write(File.join(paths.skills, "fresh/SKILL.md"), "fresh\n")
          install
        end
      end

      it "stops the removal", :aggregate_failures do
        expect { removal }.to raise_error(Dot::Agent::ConfigError, /nothing was removed: `dota install` ran since/)
        expect(tree).to include(".agents/skills/fresh/SKILL.md", ".agents/skills/tidy/SKILL.md", ".config/dot-agent/profile/context/about.md")
      end
    end

    it "after that finds no profile, and is told why" do
      File.rename(profile, File.join(File.dirname(profile), ".profile.dot-agent-checking"))
      expect { Dot::Agent::Sources.new(paths:, reporter: quiet).install }
        .to raise_error(Dot::Agent::ConfigError, %r{`dota local remove` was stopped, or is running, and has it as ~/\.config/dot-agent/\.profile\.dot-agent-checking})
    end
  end

  describe "a run killed while the profile was set aside" do
    let(:aside) { File.join(File.dirname(profile), ".profile.dot-agent-checking") }

    before { File.rename(profile, aside) }

    it "puts it back, and starts again", :aggregate_failures do
      write(File.join(aside, "context/late.md"), "late\n")
      expect { removal }.to raise_error(Dot::Agent::ConfigError, %r{context/late\.md})
      expect(File.read(File.join(profile, "context/late.md"))).to eq("late\n")
    end

    it("removes it when nothing is wrong") { expect { removal }.to change { [profile, aside].any? { File.exist?(it) } }.to(false) }

    describe "as a dry run" do
      let(:dry_run) { true }

      it { expect { removal }.not_to(change { tree }) }

      it "says where it is" do
        removal
        expect(output).to include("left the profile as #{aside}")
      end
    end

    describe "when there is another by now" do
      before { FileUtils.mkdir_p(profile) }

      it { expect { removal }.to raise_error(Dot::Agent::ConfigError, /a stopped run set aside, and there is another/) }
      it { expect { attempt }.not_to(change { tree }) }
    end
  end

  describe "a scratch repository a killed run left" do
    let(:leftover) { File.join(File.dirname(profile), ".profile.dot-agent-999999999") }

    before do
      write(File.join(leftover, ".git/HEAD"), "ref: refs/heads/main\n")
      removal
    end

    it("goes with the next run") { expect(Dir.exist?(File.dirname(profile)) ? Dir.children(File.dirname(profile)) : []).to eq([]) }
  end

  # The profile is renamed before it is deleted, so a run stopped in the
  # middle of deleting it never leaves half a profile where the next command looks.
  describe "a run stopped while it deleted the profile" do
    let(:half) { File.join(File.dirname(profile), ".profile.dot-agent-removing") }

    before do
      FileUtils.mv(profile, half)
      FileUtils.rm_rf(File.join(half, ".git"))
    end

    it { expect { removal }.to change { File.exist?(half) }.to(false) }

    it "is finished without a question" do
      described_class.new(paths:, reporter:, prompt:).call(yes: false)
      expect(output).to include("finished removing the profile")
    end

    describe "as a dry run" do
      let(:dry_run) { true }

      it { expect { removal }.not_to(change { File.exist?(half) }) }
    end

    describe "when a profile was cloned again since" do
      before do
        HermeticGit.git(root, "clone", "--quiet", "--branch", "main", File.join(root, "profile.git"), profile)
        removal
      end

      it("removes both") { expect([half, profile].select { File.exist?(it) }).to be_empty }
    end

    describe "when the leftover is a link" do
      before do
        FileUtils.mv(half, File.join(root, "precious"))
        File.symlink(File.join(root, "precious"), half)
        attempt
      end

      it { expect(File).to exist(File.join(root, "precious", ".dot-agent.yml")) }
    end
  end
end
