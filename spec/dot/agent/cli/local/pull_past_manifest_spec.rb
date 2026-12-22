# frozen_string_literal: true

require "fileutils"
require_relative "../../../../support/dies_at"
require_relative "../../../../support/fake_gh"
require_relative "../../checkout/profile_repository"

# `install` and `refresh` write into the profile, and the person may not have
# committed that. Two machines, real git, and the files as dota writes them.
RSpec.describe "dota local pull past the files dota writes", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a fake gh"

  let(:bare) { ProfileRepository.create(root) }
  let(:other) { File.join(root, "other-machine") }
  let(:path) { "config/file-manifest.csv" }
  let(:manifest) { File.join(profile, path) }
  let(:rule) { "#{path} merge=union\n" }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    FileUtils.mkdir_p(File.dirname(profile))
    HermeticGit.git(root, "clone", "--quiet", bare, other)
    write(other, ".gitattributes", rule)
    write(other, path, table("mine" => "1", "tidy" => "1"))
    share("Install")
    HermeticGit.git(root, "clone", "--quiet", bare, profile)
  end

  # @param skills [Hash{String => String}] each with a digit of its digest
  # @return [Array<String>] rows as dota writes them
  def rows(skills) = skills.map { |name, digit| ".agents/skills/#{name}/SKILL.md,#{digit * 64},up\n" }

  # @param skills [Hash{String => String}]
  # @return [String]
  def table(skills) = ["path,sha256,source\n", *rows(skills)].join

  # @param directory [String] a clone
  # @param file [String]
  # @param text [String]
  # @return [void]
  def write(directory, file, text)
    FileUtils.mkdir_p(File.dirname(File.join(directory, file)))
    File.write(File.join(directory, file), text)
  end

  # Commits everything on the other machine and pushes it.
  #
  # @param message [String]
  # @return [void]
  def share(message)
    HermeticGit.commit_all(other, message)
    HermeticGit.git(other, "push", "--quiet", "origin", "HEAD")
  end

  # @param words [String]
  # @return [String] what it said
  def pull(words = "")
    run_command_and_stop("dota local pull #{words}", fail_on_error: false)
    last_command_started.stderr
  end

  # @param arguments [Array<String>]
  # @return [String]
  def here(*) = HermeticGit.git(profile, *).chomp

  # @return [String] the commit origin has
  def theirs = HermeticGit.git(bare, "rev-parse", "main").chomp

  describe "with the manifest changed here and not committed" do
    before { File.write(manifest, table("lorenz" => "5", "mine" => "1", "tidy" => "1")) }

    describe "and changed on the other machine too" do
      before do
        write(other, path, table("bombe" => "7", "mine" => "1", "tidy" => "2"))
        write(other, "context/theirs.md", "new\n")
        share("Refresh")
      end

      it "takes origin's commit, and keeps the rows of both", :aggregate_failures do
        expect(pull).to include("updated your profile from origin", "#{path} changed here and at origin: kept what both added")
        expect(command).to have_exit_status(0)
        expect([here("rev-parse", "HEAD"), here("status", "--porcelain")]).to eq([theirs, " M #{path}"])
        expect(File.read(manifest)).to eq(table("bombe" => "7", "lorenz" => "5", "mine" => "1", "tidy" => "2"))
        expect(File.read(File.join(profile, "context/theirs.md"))).to eq("new\n")
      end

      it "does so when the change is staged" do
        here("add", path)
        pull
        expect([here("rev-parse", "HEAD"), File.read(manifest)]).to eq([theirs, table("bombe" => "7", "lorenz" => "5", "mine" => "1", "tidy" => "2")])
      end

      it "says what it would do in a dry run, and does nothing", :aggregate_failures do
        expect(pull("-n")).to include("dry run: would run `git -C #{profile} fetch origin main", "would keep the rows of both sides in #{path}")
        expect([here("log", "-1", "--format=%s"), File.read(manifest)]).to eq(["Install", table("lorenz" => "5", "mine" => "1", "tidy" => "1")])
      end

      it "refuses when a file of the person's is changed as well", :aggregate_failures do
        write(profile, "context/note.md", "a note\n")
        expect(pull).to include("changes that are not committed: context/note.md; run `dota local commit` first")
        expect(command).to have_exit_status(78)
        expect([here("log", "-1", "--format=%s"), File.read(manifest)]).to eq(["Install", table("lorenz" => "5", "mine" => "1", "tidy" => "1")])
      end

      ["# a note of mine\n", "<<<<<<< HEAD\n", "a,b\n", "\"open\n"].each do |line|
        it "takes #{line.inspect} in the manifest for the person's", :aggregate_failures do
          File.write(manifest, line, mode: "a")
          expect(pull).to include("not committed: #{path}")
          expect(File.read(manifest)).to end_with(line)
        end
      end

      it "leaves everything as it was when an ignored file is in the way", :aggregate_failures do
        write(profile, ".git/info/exclude", "theirs.md\n")
        write(profile, "context/theirs.md", "mine\n")
        before = File.read(manifest)
        expect(pull).to include("context/theirs.md", "to retry: dota local pull")
        expect([File.read(manifest), here("status", "--porcelain"), File.read(File.join(profile, "context/theirs.md"))]).to eq([before, " M #{path}", "mine\n"])
      end
    end

    it "names a link the person added, and leaves it" do
      File.symlink("note.md", File.join(profile, "context.md"))
      expect(pull).to include("not committed: context.md;")
    end

    it "goes on when only other files changed at origin", :aggregate_failures do
      write(other, "context/theirs.md", "new\n")
      share("Write")
      expect(pull).not_to include("kept what both added")
      expect([here("rev-parse", "HEAD"), File.read(manifest)]).to eq([theirs, table("lorenz" => "5", "mine" => "1", "tidy" => "1")])
    end

    it "says that nothing is new when nothing is" do
      expect(pull).to include("up to date with origin")
    end

    it "keeps it when origin deleted the file", :aggregate_failures do
      FileUtils.rm(File.join(other, path))
      share("Delete the manifest")
      before = File.read(manifest)
      pull
      expect([here("rev-parse", "HEAD"), File.read(manifest)]).to eq([theirs, before])
    end

    it "stops while a merge is unfinished" do
      write(profile, ".git/MERGE_HEAD", "#{here("rev-parse", "HEAD")}\n")
      expect(pull).to include("unfinished merge")
    end
  end

  it "takes origin's when the manifest was deleted here" do
    FileUtils.rm(manifest)
    write(other, path, table("tidy" => "2"))
    share("Refresh")
    pull
    expect([here("status", "--porcelain"), File.read(manifest)]).to eq(["", table("tidy" => "2")])
  end

  # A profile made before the manifest: both machines install, and each writes the file and the rule.
  describe "with the first manifest written on both machines" do
    before do
      FileUtils.rm([File.join(other, path), File.join(other, ".gitattributes")])
      write(other, ".gitattributes", "*.md text\n")
      share("As it was before")
      here("pull", "--quiet")
      [other, profile].each { write(it, ".gitattributes", "*.md text\n#{rule}") }
      write(other, path, table("tidy" => "1"))
      share("Install")
      write(profile, path, table("lorenz" => "5"))
    end

    it "brings them together", :aggregate_failures do
      pull
      expect(File.read(manifest)).to eq(table("lorenz" => "5", "tidy" => "1"))
      expect([here("rev-parse", "HEAD"), here("status", "--porcelain")]).to eq([theirs, " M #{path}"])
    end

    it "leaves both untracked again when an ignored file is in the way", :aggregate_failures do
      write(other, "context/theirs.md", "new\n")
      share("Write")
      { ".git/info/exclude" => "theirs.md\n", "context/theirs.md" => "mine\n" }.each { |file, text| write(profile, file, text) }
      expect(pull).to include("context/theirs.md")
      expect([here("status", "--porcelain"), File.read(manifest)]).to eq([" M .gitattributes\n?? #{path}", table("lorenz" => "5")])
    end

    it "refuses when the person added a rule of their own" do
      File.write(File.join(profile, ".gitattributes"), "*.png binary\n", mode: "a")
      expect(pull).to include("not committed: .gitattributes;")
    end
  end

  describe "with the manifest committed here, and origin ahead" do
    before do
      File.write(manifest, table("lorenz" => "5", "mine" => "1", "tidy" => "3"))
      HermeticGit.commit_all(profile, "Refresh here")
      write(other, path, table("bombe" => "7", "mine" => "1", "tidy" => "2"))
      write(other, "context/theirs.md", "new\n")
      share("Refresh there")
    end

    let(:together) { table("bombe" => "7", "lorenz" => "5", "mine" => "1", "tidy" => "2").sub(rows("tidy" => "2").first, rows([%w[tidy 2], %w[tidy 3]]).join) }

    it "merges the two, and says so", :aggregate_failures do
      expect(pull).to include("merged your commits with origin's: yours changed only #{path}", "next: `dota install`", "`dota local push`")
      expect(command).to have_exit_status(0)
      expect([here("status", "--porcelain"), File.read(manifest)]).to eq(["", together])
    end

    it "keeps both histories, and origin's version of every other file" do
      pull
      expect([here("log", "--format=%s", "HEAD^1", "-1"), here("rev-parse", "HEAD^2"), here("diff", "--name-only", "HEAD^2", "HEAD")])
        .to eq(["Refresh here", theirs, path])
    end

    describe "and ahead again after the merge" do
      before do
        pull
        write(other, "context/theirs.md", "newer\n")
        share("Write")
        pull
        here("push", "--quiet", "origin", "HEAD")
      end

      it { is_expected.to have_exit_status(0) }
      it { expect([theirs, File.read(manifest), File.read(File.join(profile, "context/theirs.md"))]).to eq([here("rev-parse", "HEAD"), together, "newer\n"]) }
    end

    it "keeps a further change that is not committed" do
      File.write(manifest, table("enigma" => "8", "lorenz" => "5", "mine" => "1", "tidy" => "3"))
      pull
      expect([File.read(manifest), here("status", "--porcelain")]).to eq([together.sub(rows("lorenz" => "5").first, rows("enigma" => "8", "lorenz" => "5").join), " M #{path}"])
    end

    it "says in a dry run that it would merge" do
      expect(pull("-n")).to include("would merge your commits with origin's when both have new ones")
    end

    describe "with a commit of the person's file as well" do
      before do
        write(profile, "context/note.md", "a note\n")
        HermeticGit.commit_all(profile, "Add a note")
      end

      it "refuses in its own words", :aggregate_failures do
        expect(pull).to include("your profile and origin both have new commits, and yours change context/note.md", "run: git -C #{profile} pull --rebase origin main")
        expect(command.stderr).not_to match(/hint:|fatal:|fast-forward/)
        expect(command).to have_exit_status(78)
        expect([here("log", "-1", "--format=%s"), here("status", "--porcelain")]).to eq(["Add a note", ""])
      end

      it "gives a command that works" do
        pull
        here(*command.stderr[/run: git -C \S+ (.*)$/, 1].split)
        expect([here("status", "--porcelain"), File.exist?(File.join(profile, "context/theirs.md"))]).to eq(["", true])
      end

      it "names the commit to make first when the manifest changed again" do
        File.write(manifest, table("enigma" => "8"))
        expect(pull).to include("run `dota local commit` first, then: git -C #{profile} pull --rebase origin main")
      end

      it "does not promise a merge in a dry run" do
        expect(pull("-n")).to include("would stop if origin has new commits too, since yours change context/note.md")
      end
    end
  end

  # What a commit added and a later one took out is still in the history a
  # merge would keep, and the next push would publish it.
  describe "with a commit here that a later one takes back" do
    before do
      share_manifest_from_there
      File.write(manifest, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      HermeticGit.commit_all(profile, "Refresh here")
    end

    # @return [void]
    def share_manifest_from_there
      write(other, path, table("mine" => "1", "tidy" => "2"))
      share("Refresh there")
    end

    # @param file [String]
    # @param text [String]
    # @return [void]
    def commit_and_revert(file, text)
      write(profile, file, text)
      HermeticGit.commit_all(profile, "Add it")
      here("revert", "--no-edit", "HEAD")
    end

    it "stops for a file of the person's", :aggregate_failures do
      commit_and_revert("context/note.md", "a note\n")
      expect(pull).to include("yours change context/note.md", "run: git -C #{profile} pull --rebase origin main")
      expect(command).to have_exit_status(78)
      expect(here("log", "-1", "--format=%s")).to start_with("Revert")
    end

    it "stops for a line of the person's in a file of dota's" do
      commit_and_revert(path, "#{table("mine" => "1")}# s3cret\n")
      expect(pull).to include("yours change #{path}")
    end

    it "merges rows of dota's that came and went" do
      commit_and_revert(path, table("enigma" => "8"))
      expect(pull).to include("merged your commits with origin's")
    end
  end

  describe "when origin's history was rewritten to take a secret out" do
    before do
      start = HermeticGit.git(other, "rev-parse", "HEAD").chomp
      write(other, "context/notes.md", "s3cret\n")
      share("Add notes")
      FileUtils.rm(File.join(other, "context/notes.md"))
      write(other, path, table("mine" => "1", "tidy" => "2"))
      share("Take the secret out")
      here("pull", "--quiet")
      HermeticGit.git(other, "reset", "--quiet", "--soft", start)
      HermeticGit.commit_all(other, "Start again")
      HermeticGit.git(other, "push", "--quiet", "--force-with-lease", "origin", "HEAD")
    end

    # @return [String] what the history here holds of the secret
    def secret = here("log", "-S", "s3cret", "--format=%s", "HEAD")

    # Runs the command the refusal gives, and nothing else.
    #
    # @return [void]
    def follow(advice) = here(*advice[/run: git -C \S+ (.*)$/, 1].shellsplit)

    it "refuses, and says what happened", :aggregate_failures do
      expect(pull).to include("origin's history was rewritten", "context/notes.md")
      expect(command).to have_exit_status(78)
      expect(secret).not_to be_empty
    end

    it "gives a command that leaves the secret out" do
      follow(pull)
      expect([secret, here("rev-parse", "HEAD"), here("status", "--porcelain")]).to eq(["", theirs, ""])
    end

    it "gives the same command when asked again" do
      expect(Array.new(3) { pull }.uniq.size).to eq(1)
    end

    it "gives a command that keeps what was only here" do
      write(profile, "context/mine.md", "mine\n")
      HermeticGit.commit_all(profile, "Add mine")
      follow(pull)
      expect([secret, here("log", "--format=%s", "origin/main..HEAD"), File.read(File.join(profile, "context/mine.md"))]).to eq(["", "Add mine", "mine\n"])
    end
  end

  # Killed before each program it starts and before each file it writes: what
  # is there is the old state or the new one, and pulling again finishes.
  describe "killed at any point" do
    let(:paths) { Dot::Agent::Paths.default(env: {}, home:).with(profile:) }
    let(:final) { table("bombe" => "7", "enigma" => "8", "lorenz" => "5", "mine" => "1", "tidy" => "2") }

    before do
      File.write(manifest, table("lorenz" => "5", "mine" => "1", "tidy" => "1"))
      HermeticGit.commit_all(profile, "Refresh here")
      File.write(manifest, table("enigma" => "8", "lorenz" => "5", "mine" => "1", "tidy" => "1"))
      write(other, path, table("bombe" => "7", "mine" => "1", "tidy" => "2"))
      share("Refresh there")
      { "user.name" => "Alan Turing", "user.email" => "alan.turing@manchester.edu" }.each { |key, value| here("config", key, value) }
      FileUtils.cp_r(profile, "#{profile}-kept")
    end

    # @param step [Integer]
    # @return [Boolean] whether the pull was killed at that step, rather than over before it
    def killed_at?(step)
      reporter = Dot::Agent::Reporter.new(err: StringIO.new)
      Process.wait2(fork do
        DiesAt.arm(step)
        Dot::Agent::Local.pull(paths:, reporter:)
        exit!(0)
      end).last.signaled?
    end

    # @return [Array<String>] what is wrong with the profile
    def damage
      lost = rows("enigma" => "8", "lorenz" => "5", "mine" => "1") - File.readlines(manifest)
      subject = here("log", "-1", "--format=%s")
      changed = here("status", "--porcelain", "--untracked-files=all").lines.map { it.split.last } - [path]
      [("lost #{lost}" if lost.any?), ("left #{changed}" if changed.any?), ("at #{subject}" unless ["Refresh here", Dot::Agent::Local::Reunion::MESSAGE].include?(subject))].compact
    end

    # @param step [Integer]
    # @return [Array, nil] the step, the damage, and what the next pull makes of it; nil when nothing was killed
    def outcome_of(step)
      FileUtils.rm_rf(profile)
      FileUtils.cp_r("#{profile}-kept", profile)
      [step, damage, pull && last_command_started.exit_status, File.read(manifest), here("status", "--porcelain")] if killed_at?(step)
    end

    it "loses no row, and finishes when run again", :aggregate_failures do
      outcomes = (1..).lazy.map { outcome_of(it) }.take_while(&:itself).to_a
      expect(outcomes).to eq(outcomes.map { [it.first, [], 0, final, " M #{path}"] })
      expect(outcomes.size).to be > 10
    end
  end
end
