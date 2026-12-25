# frozen_string_literal: true

require "fileutils"
require_relative "../../../../support/fake_gh"
require_relative "../../checkout/profile_repository"

# `dota local commit`, `push` and `pull`, with real git against a bare
# repository on disk that stands in for the private one on GitHub.
RSpec.describe "dota local commit, push and pull", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a fake gh"

  let(:bare) { ProfileRepository.create(root) }
  let(:other) { File.join(root, "other-machine") }
  let(:configuration) { File.join(profile, "config", "configuration.yml") }
  let(:note) { File.join(profile, "context", "note.md") }

  # @param directory [String]
  # @return [Array<String>] the subjects of its commits on main, newest first
  def log_of(directory) = HermeticGit.git(directory, "log", "--format=%s", "main").lines(chomp: true)

  # @param words [String] what follows `dota local`
  # @return [void]
  def local(words) = run_command_and_stop("dota local #{words}", fail_on_error: false)

  # Commits and pushes a file from another machine.
  #
  # @return [void]
  def push_from_elsewhere
    HermeticGit.git(root, "clone", "--quiet", bare, other)
    File.write(File.join(other, "elsewhere.md"), "x\n")
    HermeticGit.commit_all(other, "Written elsewhere")
    HermeticGit.git(other, "push", "--quiet", "origin", "HEAD")
  end

  # @return [void]
  def write_note
    FileUtils.mkdir_p(File.dirname(note))
    File.write(note, "a note\n")
  end

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    FileUtils.mkdir_p(File.dirname(profile))
    HermeticGit.git(root, "clone", "--quiet", bare, profile)
  end

  describe "commit" do
    before { write_note }

    describe "with changes" do
      before { local("commit") }

      it "exits 0, says 'configuration.yml is valid'", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(log_of(profile)).to eq(["Update my dot-agent profile", "Seed the profile"])
        expect(log_of(bare)).to eq(["Seed the profile"])
        expect(command.stderr).to include("configuration.yml is valid", "?? context/note.md", "next: `dota local push`")
      end
    end

    describe "with a message, through the alias" do
      before { local("c -m \"Add a note\"") }

      it { expect(log_of(profile).first).to eq("Add a note") }
    end

    describe "with a blank message" do
      before { local("commit -m ' '") }

      it { is_expected.to have_exit_status(64) }
      it { expect(log_of(profile)).to eq(["Seed the profile"]) }
    end

    describe "as a dry run" do
      before { local("commit --dry-run") }

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stderr).to include("?? context/note.md", "would commit these as \"Update my dot-agent profile\"") }
      it { expect(HermeticGit.git(profile, "status", "--porcelain")).to eq("?? context/\n") }
    end

    # A pid of the past: no system gives out numbers this high.
    describe "with what a killed pull left beside the manifest" do
      let(:leftover) { File.join(profile, "config", ".file-manifest.csv.dot-agent-999999999") }

      before { File.write(leftover, "path,sha256,source\n") }

      it "deletes it, and commits the rest", :aggregate_failures do
        local("commit")
        expect(HermeticGit.git(profile, "show", "--name-only", "--format=")).to eq("context/note.md\n")
        expect(File.exist?(leftover)).to be(false)
      end

      it "names only the rest in a dry run, and deletes nothing", :aggregate_failures do
        local("commit --dry-run")
        expect(command.stderr).to include("?? context/note.md")
        expect(command.stderr).not_to include("dot-agent-999999999")
        expect(File.exist?(leftover)).to be(true)
      end
    end

    describe "with nothing changed" do
      before do
        FileUtils.rm_rf(File.dirname(note))
        local("commit")
      end

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stderr).to include("nothing to commit") }
    end

    { "the schema refuses" => ["sources:\n  - name: x\n    type: nonsense\n", %r{/sources/0/type}],
      "JSON Schema alone cannot refuse" => ["sources:\n  - name: x\n    type: skills\n    repo: r\n    include_skills: /(/\n", %r{/sources/0/include_skills is not a valid}] }
      .each do |what, (body, message)|
        describe "with a configuration #{what}" do
          before do
            File.write(configuration, body)
            local("commit")
          end

          it "stages nothing", :aggregate_failures do
            expect(command).to have_exit_status(78)
            expect(command.stderr).to match(message)
            expect(HermeticGit.git(profile, "diff", "--cached", "--name-only")).to eq("")
            expect(log_of(profile)).to eq(["Seed the profile"])
          end
        end
      end

    describe "with a merge left unresolved" do
      before do
        HermeticGit.git(profile, "switch", "--quiet", "-c", "side")
        File.write(File.join(profile, "config", "AGENTS.md"), "side\n")
        HermeticGit.commit_all(profile, "Side")
        HermeticGit.git(profile, "switch", "--quiet", "main")
        File.write(File.join(profile, "config", "AGENTS.md"), "main\n")
        HermeticGit.commit_all(profile, "Main")
        HermeticGit.run(profile, "merge", "side")
        local("commit")
      end

      it "exits 78, says 'unresolved merge conflicts: config/AGENTS.md'", :aggregate_failures do
        expect(command).to have_exit_status(78)
        expect(command.stderr).to include("unresolved merge conflicts: config/AGENTS.md")
        expect(log_of(profile).first).to eq("Main")
      end
    end

    describe "as a dry run with a merge left unresolved" do
      before do
        HermeticGit.git(profile, "switch", "--quiet", "-c", "side")
        File.write(File.join(profile, "config", "AGENTS.md"), "side\n")
        HermeticGit.commit_all(profile, "Side")
        HermeticGit.git(profile, "switch", "--quiet", "main")
        File.write(File.join(profile, "config", "AGENTS.md"), "main\n")
        HermeticGit.commit_all(profile, "Main")
        HermeticGit.run(profile, "merge", "side")
        local("commit -n")
      end

      it "exits 78, says 'unresolved merge conflicts: config/AGENTS.md'", :aggregate_failures do
        expect(command).to have_exit_status(78)
        expect(command.stderr).to include("unresolved merge conflicts: config/AGENTS.md")
        expect(command.stderr).not_to include("would commit")
      end
    end

    describe "when git has no identity" do
      let(:identity) { false }

      before { local("commit") }

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("git could not commit your profile", "to retry: git -C #{profile} add --all") }
      it { expect(log_of(profile)).to eq(["Seed the profile"]) }
    end

    describe "in a profile without a repository of its own, inside another repository" do
      before do
        FileUtils.rm_rf(File.join(profile, ".git"))
        HermeticGit.git(home, "init", "--quiet", "--initial-branch", "main")
        local("commit")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("is not a git repository", "dota local clone REPO") }
      it { expect(HermeticGit.git(home, "diff", "--cached", "--name-only")).to eq("") }
    end

    describe "when git is not installed" do
      before do
        set_environment_variable("PATH", gh_bin)
        local("commit")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("git is not on PATH") }
    end
  end

  describe "commit with a repository cloned into it" do
    let(:nested) { File.join(profile, "src", "skills", "borrowed") }
    let(:flags) { "" }

    before do
      write_note
      HermeticGit.git(root, "clone", "--quiet", bare, nested)
      prepare
      local("commit #{flags}")
    end

    # @return [void]
    def prepare = nil

    it "exits 78, says 'src/skills/borrowed: a git repository of its own'", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(command.stderr).to include("src/skills/borrowed: a git repository of its own", "Move its .git directory out", "`repo:` source")
      expect(HermeticGit.git(profile, "diff", "--cached", "--name-only")).to eq("")
    end

    describe "as a dry run" do
      let(:flags) { "-n" }

      it { is_expected.to have_exit_status(78) }
    end

    describe "when an earlier commit recorded the link" do
      # @return [void]
      def prepare
        HermeticGit.commit_all(profile, "A bare link")
        File.write(note, "edited\n")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("src/skills/borrowed: a git repository of its own") }
    end

    describe "when it is a declared submodule" do
      # @return [void]
      def prepare
        File.write(File.join(profile, ".gitmodules"), "[submodule \"b\"]\n\tpath = src/skills/borrowed\n\turl = #{bare}\n")
        HermeticGit.commit_all(profile, "A submodule")
        File.write(note, "edited\n")
      end

      it { is_expected.to have_exit_status(0) }
    end

    describe "when the profile ignores it" do
      # @return [void]
      def prepare = File.write(File.join(profile, ".gitignore"), "src/skills/borrowed/\n")

      it { is_expected.to have_exit_status(0) }
    end
  end

  describe "when git would use another repository" do
    let(:secret) { File.join(home, "secret.txt") }

    before do
      write_note
      File.write(secret, "s3cret\n")
      HermeticGit.git(home, "init", "--quiet", "--initial-branch", "main")
      HermeticGit.git(home, "remote", "add", "origin", bare)
      FileUtils.rm_rf(File.join(profile, ".git"))
      FileUtils.mkdir_p(File.join(profile, ".git"))
    end

    %w[commit push pull].each do |name|
      it "#{name} refuses, naming both", :aggregate_failures do
        local(name)
        expect(command).to have_exit_status(78)
        expect(command.stderr).to match(/#{Regexp.escape(profile)} is not a git repository of its own: git would use the one at .*#{Regexp.escape(File.basename(home))}/)
        expect(HermeticGit.git(home, "ls-files")).to eq("")
        expect(log_of(bare)).to eq(["Seed the profile"])
      end
    end
  end

  describe "with GIT_DIR and GIT_WORK_TREE naming another repository" do
    let(:unrelated) { File.join(root, "unrelated") }
    let(:unrelated_log) { log_of(unrelated) }

    before do
      HermeticGit.git(root, "init", "--quiet", "--initial-branch", "main", unrelated)
      HermeticGit.commit_all(unrelated, "Unrelated")
      write_note
      set_environment_variable("GIT_DIR", File.join(unrelated, ".git"))
    end

    describe "commit, then push" do
      before { %w[commit push].each { local(it) } }

      it "exits 0, checks the log, unrelated log", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(log_of(bare)).to eq(["Update my dot-agent profile", "Seed the profile"])
        expect(unrelated_log).to eq(["Unrelated"])
      end
    end

    describe "commit, with GIT_WORK_TREE and GIT_INDEX_FILE set as well" do
      before do
        set_environment_variable("GIT_WORK_TREE", unrelated)
        set_environment_variable("GIT_INDEX_FILE", File.join(unrelated, ".git", "index"))
        local("commit")
      end

      it { expect(log_of(profile)).to eq(["Update my dot-agent profile", "Seed the profile"]) }
      it { expect(unrelated_log).to eq(["Unrelated"]) }
    end

    describe "pull" do
      before do
        push_from_elsewhere
        FileUtils.rm_rf(File.dirname(note))
        local("pull")
      end

      it "checks the log, unrelated log", :aggregate_failures do
        expect(log_of(profile).first).to eq("Written elsewhere")
        expect(unrelated_log).to eq(["Unrelated"])
      end
    end
  end

  # Containers, CI and `git -c` pass settings this way: an identity,
  # `safe.directory`, a credential helper. git reads core.worktree, the one
  # setting that names another directory, from the repository's own file only.
  {
    "GIT_CONFIG_COUNT" => ->(key, value) { { "GIT_CONFIG_COUNT" => "1", "GIT_CONFIG_KEY_0" => key, "GIT_CONFIG_VALUE_0" => value } },
    "GIT_CONFIG_PARAMETERS" => ->(key, value) { { "GIT_CONFIG_PARAMETERS" => "'#{key}'='#{value}'" } }
  }.each do |name, setting|
    describe "with an identity passed in #{name}" do
      before do
        write_note
        setting.call("user.email", "ada.lovelace@example.com").each { |variable, value| set_environment_variable(variable, value) }
        local("commit")
      end

      it "commits as that person", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(HermeticGit.git(profile, "log", "-1", "--format=%ae")).to eq("ada.lovelace@example.com\n")
      end
    end

    describe "with core.worktree naming another directory in #{name}" do
      let(:elsewhere) { File.join(root, "elsewhere") }

      before do
        FileUtils.mkdir_p(elsewhere)
        File.write(File.join(elsewhere, "secret.txt"), "s3cret\n")
        write_note
        setting.call("core.worktree", elsewhere).each { |variable, value| set_environment_variable(variable, value) }
        local("commit")
      end

      it("commits the profile's own files, and no other") do
        expect(HermeticGit.git(profile, "show", "--name-status", "--format=", "HEAD")).to eq("A\tcontext/note.md\n")
      end
    end
  end

  describe "with core.worktree naming another directory in the profile's own repository" do
    let(:elsewhere) { File.join(root, "elsewhere") }

    before do
      FileUtils.mkdir_p(elsewhere)
      write_note
      HermeticGit.git(profile, "config", "core.worktree", elsewhere)
      local("commit")
    end

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to match(/is not a git repository of its own: git would use the one at .*elsewhere/) }
    it { expect(log_of(profile)).to eq(["Seed the profile"]) }
  end

  describe "with status.branch, colours and relative paths set in git's configuration" do
    let(:git_extra_config) { "[status]\n\tbranch = true\n\tshort = true\n\trelativePaths = true\n[color]\n\tui = always\n" }

    describe "commit on a clean profile" do
      before { local("commit") }

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stderr).to include("nothing to commit") }
    end

    describe "commit with a change" do
      before do
        write_note
        local("commit")
      end

      it "exits 0, lists the note", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(command.stderr).to include("    ?? context/note.md\n")
        expect(command.stderr).not_to include("## main")
      end
    end

    describe "pull on a clean profile" do
      before do
        push_from_elsewhere
        local("pull")
      end

      it { is_expected.to have_exit_status(0) }
      it { expect(log_of(profile).first).to eq("Written elsewhere") }
    end
  end

  describe "without a profile" do
    before { FileUtils.rm_rf(profile) }

    %w[commit push pull].each do |name|
      it "#{name} says how to get one", :aggregate_failures do
        local(name)
        expect(command).to have_exit_status(78)
        expect(command.stderr).to include("dota local generate REPO", "dota local clone REPO")
      end
    end
  end

  describe "without an origin" do
    before { HermeticGit.git(profile, "remote", "remove", "origin") }

    %w[push pull].each do |name|
      it "#{name} says how to add one", :aggregate_failures do
        local(name)
        expect(command).to have_exit_status(78)
        expect(command.stderr).to include("git -C #{profile} remote add origin URL")
      end
    end
  end

  describe "push" do
    before do
      write_note
      HermeticGit.commit_all(profile, "Add a note")
    end

    describe "with a commit origin lacks" do
      before { local("push") }

      it "exits 0, checks the log", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(log_of(bare)).to eq(["Add a note", "Seed the profile"])
        expect(command.stderr).to include("pushed your profile to origin (#{bare})")
        expect(command.stderr).not_to include("not committed")
      end
    end

    describe "with more changes that are not committed" do
      before do
        File.write(note, "edited\n")
        local("push")
      end

      it "exits 0, says 'not committed stay here'", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(command.stderr).to include("not committed stay here; commit them with `dota local commit`")
      end
    end

    # A setting git takes from the environment, or from ~/.gitconfig.
    describe "with a push address that is not origin's" do
      let(:other_bare) { File.join(root, "other.git") }

      before do
        HermeticGit.git(root, "init", "--quiet", "--bare", other_bare)
        { "GIT_CONFIG_COUNT" => "1", "GIT_CONFIG_KEY_0" => "remote.origin.pushurl", "GIT_CONFIG_VALUE_0" => other_bare }
          .each { |name, value| set_environment_variable(name, value) }
      end

      it "says where the push went", :aggregate_failures do
        local("push")
        expect(log_of(other_bare).first).to eq("Add a note")
        expect(command.stderr).to include("pushed your profile to origin (#{other_bare})")
      end

      it "says where it would go in a dry run" do
        local("push -n")
        expect(command.stderr).to include("push -u origin HEAD`, to #{other_bare}")
      end
    end

    describe "with credentials in origin's address" do
      before do
        HermeticGit.git(profile, "remote", "set-url", "origin", "https://alan:s3cret@git.example.com/profile.git")
        local("push -n")
      end

      it { expect(command.stderr).to include("git.example.com/profile.git") }
      it { expect(command.stderr).not_to include("s3cret") }
    end

    describe "as a dry run" do
      before { local("push -n") }

      it "exits 0, checks the log", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(log_of(bare)).to eq(["Seed the profile"])
        expect(command.stderr).to include("would run `git -C #{profile} push -u origin HEAD`")
      end
    end

    describe "when origin has commits of its own" do
      before do
        push_from_elsewhere
        local("push")
      end

      it "exits 78, checks the log", :aggregate_failures do
        expect(command).to have_exit_status(78)
        expect(command.stderr).to include("to retry: git -C #{profile} pull --rebase origin main && git -C #{profile} push -u origin HEAD")
        expect(log_of(bare).first).to eq("Written elsewhere")
      end
    end

    describe "before the first commit" do
      before do
        FileUtils.rm_rf(File.join(profile, ".git"))
        HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
        HermeticGit.git(profile, "remote", "add", "origin", bare)
        local("push")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("no commit to push") }
    end
  end

  describe "pull" do
    before { push_from_elsewhere }

    describe "when origin is ahead" do
      before { local("pull") }

      it "exits 0, says 'updated your profile from origin'", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(log_of(profile).first).to eq("Written elsewhere")
        expect(command.stderr).to include("updated your profile from origin", "next: `dota install`")
      end
    end

    describe "a second time" do
      before { 2.times { local("pull") } }

      it { expect(command.stderr).to include("up to date with origin") }
    end

    describe "for a profile elsewhere" do
      let(:elsewhere) { File.join(root, "my profile") }

      before do
        FileUtils.mv(profile, elsewhere)
        local("pull --profile '#{elsewhere}'")
      end

      it { expect(command.stderr).to include("next: `dota install --profile #{elsewhere.shellescape}`") }
    end

    describe "with local changes, untracked ones included" do
      before do
        write_note
        local("pull")
      end

      it "exits 78, says 'run dota local commit first'", :aggregate_failures do
        expect(command).to have_exit_status(78)
        expect(command.stderr).to include("run `dota local commit` first")
        expect(log_of(profile)).to eq(["Seed the profile"])
      end
    end

    describe "when both sides have commits, and git is set to rebase" do
      let(:git_extra_config) { "[pull]\n\trebase = true\n" }

      before do
        write_note
        HermeticGit.commit_all(profile, "Add a note")
        local("pull")
      end

      it "exits 78, says 'yours change context/note.md'", :aggregate_failures do
        expect(command).to have_exit_status(78)
        expect(log_of(profile)).to eq(["Add a note", "Seed the profile"])
        expect(command.stderr).to include("yours change context/note.md", "run: git -C #{profile} pull --rebase origin main")
      end
    end

    describe "when origin adds a file that is ignored here" do
      let(:env_file) { File.join(profile, ".env") }

      before do
        File.write(File.join(profile, ".git", "info", "exclude"), ".env\n")
        File.write(env_file, "KEY=mine\n")
        File.write(File.join(other, ".env"), "KEY=theirs\n")
        HermeticGit.commit_all(other, "Add .env")
        HermeticGit.git(other, "push", "--quiet", "origin", "HEAD")
        local("pull")
      end

      it "exits 78, says '.env'", :aggregate_failures do
        expect(command).to have_exit_status(78)
        expect(File.read(env_file)).to eq("KEY=mine\n")
        expect(command.stderr).to include(".env", "to retry: git -C #{profile} fetch origin main")
      end
    end

    describe "as a dry run" do
      before { local("pull -n") }

      it "exits 0, checks the log", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(log_of(profile)).to eq(["Seed the profile"])
        expect(command.stderr).to include("would run `git -C #{profile} fetch origin main && git -C #{profile} merge --ff-only --no-overwrite-ignore FETCH_HEAD`")
      end
    end

    describe "with no branch checked out" do
      before do
        HermeticGit.git(profile, "checkout", "--quiet", "--detach")
        local("pull")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("no branch checked out") }
    end

    describe "when there is no commit here yet, and an ignored file origin has too" do
      let(:env_file) { File.join(profile, ".env") }

      before do
        File.write(File.join(other, ".env"), "KEY=theirs\n")
        HermeticGit.commit_all(other, "Add .env")
        HermeticGit.git(other, "push", "--quiet", "origin", "HEAD")
        FileUtils.rm_rf(File.join(profile, ".git"))
        HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
        HermeticGit.git(profile, "remote", "add", "origin", bare)
        File.write(File.join(profile, ".git", "info", "exclude"), "*\n")
        File.write(env_file, "KEY=mine\n")
      end

      ["pull", "pull -n"].each do |words|
        it "#{words} refuses and leaves the file alone", :aggregate_failures do
          local(words)
          expect(command).to have_exit_status(78)
          expect(command.stderr).to include("has no commit yet", "`dota local clone REPO`")
          expect(File.read(env_file)).to eq("KEY=mine\n")
        end
      end
    end

    describe "when origin cannot be reached" do
      before do
        FileUtils.rm_rf(bare)
        local("pull")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("git could not pull your profile", "to retry: git -C #{profile} fetch origin main && git -C #{profile} merge --ff-only --no-overwrite-ignore FETCH_HEAD") }
    end
  end
end
