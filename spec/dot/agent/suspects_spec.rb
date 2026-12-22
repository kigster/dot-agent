# frozen_string_literal: true

require "digest"
require "stringio"
require "tty-prompt"
require_relative "../../support/fake_gh"

# What looks like a secret in a profile's changes and unpushed commits, and
# what each command that commits or pushes makes of it.
RSpec.describe Dot::Agent::Suspects do
  include_context "with a fake gh"

  # Put together here, so that no scanner takes this file for a leak.
  let(:secret) { "ghp_x7Kq9mZ2pL4vR8tW3nB6yH1cF5sJ0dGaQeUi" }
  let(:paths) { Dot::Agent::Paths.default(env: world_environment, home:) }
  let(:err) { StringIO.new }
  let(:output) { err.string }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:git) { Dot::Agent::ProfileGit.new(directory: profile) }
  let(:suspects) { described_class.new(paths:, reporter:) }
  let(:bare) { File.join(root, "profile.git") }

  before do
    write("config/configuration.yml", "sources: []\n")
    write(".dot-agent.yml", "schema_version: 1\ntype: personal-profile\n")
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.commit_all(profile, "Start")
    HermeticGit.git(root, "init", "--quiet", "--bare", bare)
    HermeticGit.git(profile, "remote", "add", "origin", bare)
    HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD")
  end

  # Whatever happens, the value is never shown.
  after { expect(output).not_to include(secret) } # rubocop:disable RSpec/ExpectInHook

  # @param relative [String]
  # @param text [String]
  # @return [void]
  def write(relative, text)
    FileUtils.mkdir_p(File.dirname(File.join(profile, relative)))
    File.write(File.join(profile, relative), text)
  end

  # @return [Array<String>] the subjects of the commits origin has, newest first
  def pushed = HermeticGit.git(bare, "log", "--format=%s", "main").lines(chomp: true)

  # @return [Array<String>]
  def committed = HermeticGit.git(profile, "log", "--format=%s", "main").lines(chomp: true)

  describe "a change that holds one" do
    before { write("context/my notes.md", "# Notes\n\ntoken #{secret}\n") }

    it "is named by file and line", :aggregate_failures do
      expect(suspects.in_changes?(git)).to be(true)
      expect(output).to include("context/my notes.md:3 looks like it holds a GitHub Personal Access Token")
    end

    it("counts only where it is asked about") { expect(suspects.in_changes?(git, "config")).to be(false) }

    describe "when install offers to commit" do
      let(:prompt) { instance_double(TTY::Prompt, yes?: true) }

      { "with -y" => { yes: true }, "at a terminal" => {}, "in a dry run" => { dry_run: true } }.each do |what, options|
        it "offers nothing #{what}, and says why", :aggregate_failures do
          Dot::Agent::ProfileSync.new(paths:, reporter:, prompt:).call(**options)
          expect([committed, pushed]).to all(eq(["Start"]))
          expect(prompt).not_to have_received(:yes?)
          expect(output).to include("context/my notes.md:3 looks", "`-y` does not change that", "run `dota local commit`, then `dota local push`")
        end
      end
    end

    describe "when somebody runs `dota local commit`" do
      before { Dot::Agent::Local.commit(paths:, reporter:, message: "Mine", dry_run: false) }

      it("commits it, since that is the deliberate way") { expect(committed).to eq(%w[Mine Start]) }
      it("says so before it does") { expect(output.index("my notes.md:3 looks")).to be < output.index("committed your profile") }
      it("says how to undo it") { expect(output).to include("commit --amend -a` before you push") }
    end
  end

  describe "a commit that is not pushed" do
    before do
      write("context/a.md", "a\n#{secret}\n")
      HermeticGit.commit_all(profile, "Add a")
      File.delete(File.join(profile, "context/a.md"))
      HermeticGit.commit_all(profile, "Take it out again")
    end

    it "is read as it was committed, though a later one took it out", :aggregate_failures do
      expect(suspects.in_unpushed?(git)).to be(true)
      expect(output).to include("context/a.md:2, in commit #{HermeticGit.git(profile, "rev-parse", "HEAD~1")[0, 10]}, looks like it holds a GitHub")
    end

    it "is not offered for a push by install", :aggregate_failures do
      Dot::Agent::ProfileSync.new(paths:, reporter:, prompt: nil).call(yes: true)
      expect(pushed).to eq(["Start"])
      expect(output).to include("when nothing is, run `dota local push`")
    end

    it "is pushed by `dota local push`, after a warning", :aggregate_failures do
      Dot::Agent::Local.push(paths:, reporter:, dry_run: false)
      expect(pushed.first).to eq("Take it out again")
      expect(output.index("context/a.md:2")).to be < output.index("pushed your profile")
    end

    it "is nothing to say once it is pushed" do
      HermeticGit.git(profile, "push", "--quiet")
      expect(suspects.in_unpushed?(git)).to be(false)
    end
  end

  describe "commits before the first push" do
    before do
      HermeticGit.git(profile, "remote", "remove", "origin")
      write("né w\t.md", "#{secret}\n")
      HermeticGit.commit_all(profile, "Add")
    end

    it("are all read, whatever a file is called") { expect(git.unpushed_files.map(&:path)).to contain_exactly(".dot-agent.yml", "config/configuration.yml", "né w\t.md") }
    it("are found") { expect(suspects.in_unpushed?(git)).to be(true) }
  end

  describe "one written while a merge was resolved" do
    before do
      HermeticGit.git(profile, "checkout", "--quiet", "-b", "side")
      write("side.md", "x\n")
      HermeticGit.commit_all(profile, "Side")
      HermeticGit.git(profile, "checkout", "--quiet", "main")
      write("main.md", "x\n")
      HermeticGit.commit_all(profile, "Main")
      HermeticGit.git(profile, "merge", "--quiet", "--no-commit", "side")
      write("side.md", "#{secret}\n")
      HermeticGit.commit_all(profile, "Merge side")
    end

    it("is found") { expect(suspects.in_unpushed?(git)).to be(true) }
  end

  # Names and digests side by side could read like passwords, and it is in nearly every commit.
  describe "the file manifest" do
    before do
      names = %w[authentication.md access_token.md api-key.md secret.md credentials.json password.py token]
      rows = names.map { ".agents/skills/x/#{it},#{Digest::SHA256.hexdigest(it)},upstream\n" }
      write("config/file-manifest.csv", "path,sha256,source\n#{rows.join}")
    end

    it("is no secret") { expect(suspects.in_changes?(git)).to be(false) }
  end

  describe "more than fit on a screen" do
    before { write("many.md", "#{secret}\n" * 25) }

    it "are counted", :aggregate_failures do
      suspects.in_changes?(git)
      expect(output.scan("looks like it holds").size).to eq(20)
      expect(output).to include("... and 5 more")
    end
  end
end
