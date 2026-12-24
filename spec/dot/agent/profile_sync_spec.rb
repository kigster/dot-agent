# frozen_string_literal: true

require "open3"
require "stringio"
require "tty-prompt"
require_relative "../../support/fake_gh"
require_relative "checkout/profile_repository"

# What install offers once it is done: commit the profile's changes and
# push them, with real git against a bare repository on disk.
RSpec.describe Dot::Agent::ProfileSync do
  subject(:sync) { described_class.new(paths:, reporter:, prompt:).call(yes:, dry_run:) }

  include_context "with a fake gh"

  let(:paths) { Dot::Agent::Paths.default(env: world_environment, home:) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:prompt) { nil }
  let(:yes) { false }
  let(:dry_run) { false }
  let(:bare) { File.join(root, "profile.git") }
  let(:origin) { true }
  let(:edited) { true }
  let(:pushed) { true }

  # @param directory [String]
  # @return [String] the subjects of its commits on main, newest first
  def log_of(directory) = Open3.capture2e(ProfileRepository::GIT, "-C", directory, "log", "--format=%s", "main").first

  before do
    FileUtils.mkdir_p(File.join(profile, "config"))
    File.write(File.join(profile, "config", "configuration.yml"), "sources: []\n")
    HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
    HermeticGit.commit_all(profile, "Start my dot-agent profile")
    HermeticGit.git(root, "init", "--quiet", "--bare", bare)
    HermeticGit.git(profile, "remote", "add", "origin", bare) if origin
    HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD") if origin && pushed
    File.write(File.join(profile, "config", "configuration.yml"), "agents: []\n") if edited
  end

  describe "with -y" do
    let(:yes) { true }

    before { sync }

    it "says 'committed your profile as', checks the log", :aggregate_failures do
      expect(log_of(bare)).to eq("Update my dot-agent profile\nStart my dot-agent profile\n")
      expect(err.string).to include("committed your profile as \"Update my dot-agent profile\"", "origin is #{bare}", "pushed your profile to origin (#{bare})")
    end
  end

  describe "with what a killed pull left beside the manifest" do
    let(:leftover) { File.join(profile, "config", ".file-manifest.csv.dot-agent-999999999") }
    let(:yes) { true }

    before do
      File.write(leftover, "path,sha256,source\n")
      sync
    end

    it "commits the rest", :aggregate_failures do
      expect(HermeticGit.git(profile, "show", "--name-only", "--format=")).to eq("config/configuration.yml\n")
      expect(File.exist?(leftover)).to be(false)
    end

    context "when it is a dry run" do
      let(:dry_run) { true }

      it("deletes nothing") { expect(File.exist?(leftover)).to be(true) }
    end
  end

  describe "with nobody at a terminal" do
    before { sync }

    it "commits nothing, lists what a commit would take", :aggregate_failures do
      expect(err.string).to include("has changes that are not committed", "git -C #{profile} add --all && git -C #{profile} commit -m Update\\ my\\ dot-agent\\ profile")
      expect(err.string).to include("git -C #{profile} push -u origin HEAD")
      expect(log_of(profile)).to eq("Start my dot-agent profile\n")
      expect(err.string).to include("     M config/configuration.yml")
    end
  end

  describe "limited to some paths" do
    let(:sync) { described_class.new(paths:, reporter:, prompt:).call(yes: true, only:) }
    let(:only) { ["context/new.md"] }

    before do
      FileUtils.mkdir_p(File.join(profile, "context"))
      File.write(File.join(profile, "context", "new.md"), "new\n")
      sync
    end

    it "commits those, leaves the rest", :aggregate_failures do
      expect(HermeticGit.git(profile, "show", "--name-only", "--format=")).to eq("context/new.md\n")
      expect(HermeticGit.git(profile, "status", "--porcelain")).to eq(" M config/configuration.yml\n")
    end

    context "when the list is empty" do
      let(:only) { [] }

      it("commits nothing, rather than everything") { expect(log_of(profile)).to eq("Start my dot-agent profile\n") }
    end
  end

  describe "with more changed files than it lists" do
    before do
      FileUtils.mkdir_p(File.join(profile, "context"))
      25.times { File.write(File.join(profile, "context", format("note-%02d.md", it)), "x\n") }
      sync
    end

    it { expect(err.string).to include("?? context/note-18.md", "... and 6 more") }
    it { expect(err.string).not_to include("note-24.md") }
  end

  describe "as a dry run, even with -y" do
    let(:yes) { true }
    let(:dry_run) { true }

    before { sync }

    it { expect(err.string).to include("to keep it, run:") }
    it { expect(log_of(profile)).to eq("Start my dot-agent profile\n") }
  end

  describe "at a terminal, answering yes" do
    let(:prompt) { instance_double(TTY::Prompt, yes?: true) }

    before { sync }

    it "checks the prompt, log", :aggregate_failures do
      expect(prompt).to have_received(:yes?).with("Commit your profile as \"Update my dot-agent profile\" and push it to origin?", default: true)
      expect(log_of(bare)).to start_with("Update my dot-agent profile\n")
    end
  end

  describe "at a terminal, answering no" do
    let(:prompt) { instance_double(TTY::Prompt, yes?: false) }

    before { sync }

    it { expect(log_of(profile)).to eq("Start my dot-agent profile\n") }
    it { expect(err.string).to include("to keep it, run:") }
  end

  describe "at a terminal, cancelling" do
    let(:prompt) { instance_double(TTY::Prompt).tap { allow(it).to receive(:yes?).and_raise(TTY::Reader::InputInterrupt) } }

    it { expect { sync }.to raise_error(Interrupt) }
  end

  describe "at a terminal whose input ends" do
    let(:prompt) { Dot::Agent::TerminalPrompt.new(input: File.open(File::NULL), output: StringIO.new) }

    before { sync }

    it("commits nothing") { expect(log_of(profile)).to eq("Start my dot-agent profile\n") }
    it { expect(err.string).to include("the input ended before you answered", "to keep it, run:") }
  end

  describe "with commits that are not pushed, and nothing edited" do
    let(:prompt) { instance_double(TTY::Prompt, yes?: true) }
    let(:edited) { false }
    let(:pushed) { false }

    before { sync }

    it "says 'has commits that are not pushed', checks the prompt, log", :aggregate_failures do
      expect(prompt).to have_received(:yes?).with("Push your profile to origin?", default: true)
      expect(err.string).to include("has commits that are not pushed")
      expect(log_of(bare)).to eq("Start my dot-agent profile\n")
    end
  end

  describe "with nothing to commit or push" do
    let(:edited) { false }

    before { sync }

    it { expect(err.string).to eq("") }
  end

  describe "without an origin" do
    let(:origin) { false }
    let(:yes) { true }

    before { sync }

    it { expect(log_of(profile)).to eq("Update my dot-agent profile\nStart my dot-agent profile\n") }
    it { expect(err.string).not_to include("pushed") }
  end

  describe "for a profile that is not a git repository" do
    let(:yes) { true }

    before do
      FileUtils.rm_rf(File.join(profile, ".git"))
      sync
    end

    it { expect(err.string).to eq("") }
  end

  describe "with status.branch set, and nothing to commit or push" do
    let(:git_extra_config) { "[status]\n\tbranch = true\n" }
    let(:edited) { false }
    let(:yes) { true }

    before { sync }

    it { expect(err.string).to eq("") }
    it { expect(log_of(profile)).to eq("Start my dot-agent profile\n") }
  end

  describe "with an empty .git, inside a home directory kept in git" do
    let(:yes) { true }

    before do
      HermeticGit.git(home, "init", "--quiet", "--initial-branch", "main")
      FileUtils.rm_rf(File.join(profile, ".git"))
      FileUtils.mkdir_p(File.join(profile, ".git"))
      sync
    end

    it { expect(err.string).to include("is not a git repository of its own") }
    it { expect(HermeticGit.git(home, "ls-files")).to eq("") }
  end

  describe "with GIT_DIR naming another repository" do
    let(:yes) { true }
    let(:unrelated) { File.join(root, "unrelated") }

    before do
      HermeticGit.git(root, "init", "--quiet", "--initial-branch", "main", unrelated)
      HermeticGit.commit_all(unrelated, "Unrelated")
      ENV["GIT_DIR"] = File.join(unrelated, ".git")
      sync
      ENV.delete("GIT_DIR")
    end

    it "checks the log", :aggregate_failures do
      expect(log_of(unrelated)).to eq("Unrelated\n")
      expect(log_of(bare)).to start_with("Update my dot-agent profile\n")
    end
  end

  describe "for a repository git cannot read" do
    let(:yes) { true }

    before do
      File.write(File.join(profile, ".git", "HEAD"), "nonsense\n")
      sync
    end

    it { expect(err.string).to include("git could not find the repository of #{profile}") }
    it { expect(err.string).not_to include("committed") }
  end

  # Two commits pushed from here, then origin moved back by one from another
  # machine, the way a commit is taken out again.
  describe "when origin dropped a commit this profile still has" do
    let(:edited) { false }
    let(:other) { File.join(root, "other-machine") }

    before do
      File.write(File.join(profile, "config", "secret.md"), "s3cret\n")
      HermeticGit.commit_all(profile, "Add a secret")
      HermeticGit.git(profile, "push", "--quiet", "origin", "HEAD")
      HermeticGit.git(root, "clone", "--quiet", "--branch", "main", bare, other)
      HermeticGit.git(other, "reset", "--quiet", "--hard", "HEAD~1")
      HermeticGit.git(other, "push", "--quiet", "--force", "origin", "HEAD")
    end

    describe "and a pull has seen that" do
      let(:prompt) { instance_double(TTY::Prompt, yes?: true) }

      before do
        HermeticGit.git(profile, "fetch", "--quiet", "origin")
        sync
      end

      it "asks nothing", :aggregate_failures do
        expect(prompt).not_to have_received(:yes?)
        expect(log_of(bare)).to eq("Start my dot-agent profile\n")
        expect(err.string).to include("origin dropped a commit that your profile still has", "Add a secret", "so your profile was not pushed")
      end
    end

    describe "and a pull has seen that, with changes to commit" do
      let(:prompt) { instance_double(TTY::Prompt, yes?: true) }

      before do
        HermeticGit.git(profile, "fetch", "--quiet", "origin")
        File.write(File.join(profile, "config", "configuration.yml"), "agents: []\n")
        sync
      end

      it "offers the commit alone", :aggregate_failures do
        expect(prompt).to have_received(:yes?).with("Commit your profile as \"Update my dot-agent profile\"?", default: true)
        expect(log_of(profile)).to start_with("Update my dot-agent profile\nAdd a secret\n")
        expect(log_of(bare)).to eq("Start my dot-agent profile\n")
      end
    end

    describe "and nothing here knows yet, with -y and changes to commit" do
      let(:yes) { true }

      before { File.write(File.join(profile, "config", "configuration.yml"), "agents: []\n") }

      it "refuses to push, after the commit", :aggregate_failures do
        expect { sync }.to raise_error(Dot::Agent::ConfigError, /your files are installed, but nothing was pushed, because origin dropped a commit/)
        expect(log_of(bare)).to eq("Start my dot-agent profile\n")
        expect(log_of(profile)).to start_with("Update my dot-agent profile\n")
      end
    end
  end

  describe "when the push fails" do
    let(:yes) { true }

    before { FileUtils.rm_rf(bare) }

    it { expect { sync }.to raise_error(Dot::Agent::ConfigError, /git could not push your profile: .*\nto retry: git -C \S+ push -u origin HEAD/m) }
  end

  describe "when the commit fails" do
    let(:yes) { true }
    let(:git_extra_config) { "[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = /usr/bin/false\n" }

    it { expect { sync }.to raise_error(Dot::Agent::ConfigError, /your files are installed, but git could not commit your profile/) }
  end
end
