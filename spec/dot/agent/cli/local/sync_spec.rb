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

      it { is_expected.to have_exit_status(0) }
      it { expect(log_of(profile)).to eq(["Update my dot-agent profile", "Seed the profile"]) }
      it { expect(log_of(bare)).to eq(["Seed the profile"]) }
      it { expect(command.stderr).to include("configuration.yml is valid", "?? context/note.md", "next: `dota local push`") }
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

    describe "with nothing changed" do
      before do
        FileUtils.rm_rf(File.dirname(note))
        local("commit")
      end

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stderr).to include("nothing to commit") }
    end

    { "the schema refuses" => ["sources:\n  - name: x\n    type: nonsense\n", %r{/sources/0/type}],
      "only the installer refuses" => ["sources:\n  - name: x\n    type: skills\n    repo: r\n    include_skills: /(/\n", /x: include_skills/] }
      .each do |what, (body, message)|
        describe "with a configuration #{what}" do
          before do
            File.write(configuration, body)
            local("commit")
          end

          it { is_expected.to have_exit_status(78) }
          it { expect(command.stderr).to match(message) }
          it("stages nothing") { expect(HermeticGit.git(profile, "diff", "--cached", "--name-only")).to eq("") }
          it { expect(log_of(profile)).to eq(["Seed the profile"]) }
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

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("unresolved merge conflicts: config/AGENTS.md") }
      it { expect(log_of(profile).first).to eq("Main") }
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

      it { is_expected.to have_exit_status(0) }
      it { expect(log_of(bare)).to eq(["Add a note", "Seed the profile"]) }
      it { expect(command.stderr).to include("pushed your profile to origin") }
      it { expect(command.stderr).not_to include("not committed") }
    end

    describe "with more changes that are not committed" do
      before do
        File.write(note, "edited\n")
        local("push")
      end

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stderr).to include("not committed stay here; commit them with `dota local commit`") }
    end

    describe "as a dry run" do
      before { local("push -n") }

      it { is_expected.to have_exit_status(0) }
      it { expect(log_of(bare)).to eq(["Seed the profile"]) }
      it { expect(command.stderr).to include("would run `git -C #{profile} push -u origin HEAD`") }
    end

    describe "when origin has commits of its own" do
      before do
        push_from_elsewhere
        local("push")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("to retry: git -C #{profile} pull --rebase origin main && git -C #{profile} push -u origin HEAD") }
      it { expect(log_of(bare).first).to eq("Written elsewhere") }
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

      it { is_expected.to have_exit_status(0) }
      it { expect(log_of(profile).first).to eq("Written elsewhere") }
      it { expect(command.stderr).to include("updated your profile from origin", "next: `dota install`") }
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

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("run `dota local commit` first") }
      it { expect(log_of(profile)).to eq(["Seed the profile"]) }
    end

    describe "when both sides have commits, and git is set to rebase" do
      let(:git_extra_config) { "[pull]\n\trebase = true\n" }

      before do
        write_note
        HermeticGit.commit_all(profile, "Add a note")
        local("pull")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(log_of(profile)).to eq(["Add a note", "Seed the profile"]) }
      it { expect(command.stderr).to include("to retry: git -C #{profile} pull --rebase origin main") }
    end

    describe "as a dry run" do
      before { local("pull -n") }

      it { is_expected.to have_exit_status(0) }
      it { expect(log_of(profile)).to eq(["Seed the profile"]) }
      it { expect(command.stderr).to include("would run `git -C #{profile} pull --ff-only origin main`") }
    end

    describe "with no branch checked out" do
      before do
        HermeticGit.git(profile, "checkout", "--quiet", "--detach")
        local("pull")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("no branch checked out") }
    end

    describe "when origin cannot be reached" do
      before do
        FileUtils.rm_rf(bare)
        local("pull")
      end

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("git could not pull your profile", "to retry: git -C #{profile} pull --ff-only origin main") }
    end
  end
end
