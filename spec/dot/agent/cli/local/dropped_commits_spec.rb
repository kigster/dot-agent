# frozen_string_literal: true

require "fileutils"
require "shellwords"
require_relative "../../../../support/fake_gh"
require_relative "../../checkout/profile_repository"

# A common way to take the latest commit out of a repository is to reset to
# the one before it and force-push. Here two commits are pushed from this
# machine, and another machine moves origin back by one: origin is then an
# ancestor of the profile, and only git's reflog of origin's branch knows
# that the commit was dropped rather than never pushed.
RSpec.describe "dota local pull and push after origin dropped a commit", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with a fake gh"

  let(:bare) { ProfileRepository.create(root) }
  let(:other) { File.join(root, "other-machine") }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    FileUtils.mkdir_p(File.dirname(profile))
    HermeticGit.git(root, "clone", "--quiet", bare, profile)
    add("context/notes.md", "notes\n", "Add notes")
    add("context/secret.md", "s3cret\n", "Add a secret")
    here("push", "--quiet", "origin", "HEAD")
    HermeticGit.git(root, "clone", "--quiet", bare, other)
    HermeticGit.git(other, "reset", "--quiet", "--hard", "HEAD~1")
    HermeticGit.git(other, "push", "--quiet", "--force", "origin", "HEAD")
  end

  # @param file [String] relative to the profile
  # @param text [String]
  # @param message [String]
  # @return [void]
  def add(file, text, message)
    FileUtils.mkdir_p(File.dirname(File.join(profile, file)))
    File.write(File.join(profile, file), text)
    HermeticGit.commit_all(profile, message)
  end

  # @param arguments [Array<String>]
  # @return [String]
  def here(*) = HermeticGit.git(profile, *).chomp

  # @param directory [String]
  # @return [Array<String>] the subjects of its commits on main, newest first
  def log_of(directory) = HermeticGit.git(directory, "log", "--format=%s", "main").lines(chomp: true)

  # @param words [String] what follows `dota local`
  # @return [String] what it said
  def local(words)
    run_command_and_stop("dota local #{words}", fail_on_error: false)
    last_command_started.stderr
  end

  # Runs the command the refusal gives for one choice, and nothing else.
  #
  # @param advice [String] what dota said
  # @param choice [String] `drop` or `publish`
  # @return [void]
  def follow(advice, choice) = here(*advice[/^to #{choice} it[^:]*: git -C \S+ (.*)$/, 1].shellsplit)

  # @return [String] the dropped commit, as the refusal names it
  def dropped = here("rev-parse", "--short", HermeticGit.git(other, "rev-parse", "ORIG_HEAD").chomp)

  describe "with a change that is not committed" do
    before { File.write(File.join(profile, "context/notes.md"), "more\n") }

    it "says to commit first, and then the command it gives works", :aggregate_failures do
      advice = local("push")
      expect(advice).to include("to drop it here too, after `dota local commit`: git -C ")
      local("commit -m Mine")
      follow(advice, "drop")
      expect(log_of(profile)).to eq(["Mine", "Add notes", *log_of(bare).drop(1)])
    end
  end

  describe "pull" do
    it "says that origin dropped the commit, and keeps it", :aggregate_failures do
      expect(local("pull")).to include("origin dropped a commit that your profile still has: #{dropped} Add a secret")
      expect(command).to have_exit_status(78)
      expect(command.stderr).not_to include("up to date")
      expect(log_of(profile).first).to eq("Add a secret")
    end

    it "says it again when asked again" do
      expect(Array.new(2) { local("pull") }.uniq).to contain_exactly(include("origin dropped a commit"))
    end

    it "gives a command that drops it here too" do
      follow(local("pull"), "drop")
      expect([log_of(profile), File.exist?(File.join(profile, "context/secret.md")), here("status", "--porcelain")]).to eq([log_of(bare), false, ""])
    end

    it "gives a command that keeps what was only here" do
      add("context/mine.md", "mine\n", "Add mine")
      follow(local("pull"), "drop")
      expect(log_of(profile)).to eq(["Add mine", *log_of(bare)])
    end

    it "gives a command that publishes it again, after which the pull is up to date", :aggregate_failures do
      follow(local("pull"), "publish")
      expect(log_of(bare).first).to eq("Add a secret")
      expect(local("pull")).to include("up to date with origin")
    end

    it "says in a dry run that it would stop, once a pull has seen it", :aggregate_failures do
      local("pull")
      expect(local("pull -n")).to include("dry run: would stop: origin dropped a commit")
      expect(command).to have_exit_status(0)
    end
  end

  describe "push" do
    it "refuses before any pull, and pushes nothing", :aggregate_failures do
      expect(local("push")).to include("nothing was pushed, because origin dropped a commit that your profile still has: #{dropped} Add a secret")
      expect(command).to have_exit_status(78)
      expect(log_of(bare)).to eq(["Add notes", "Seed the profile"])
    end

    it "refuses after a pull" do
      local("pull")
      expect(local("push")).to include("origin dropped a commit")
    end

    it "refuses in a dry run, once a pull has seen it", :aggregate_failures do
      local("pull")
      expect(local("push -n")).to include("nothing was pushed, because origin dropped a commit")
      expect(command).to have_exit_status(78)
    end

    it "gives a command that publishes it again" do
      follow(local("push"), "publish")
      expect(log_of(bare).first).to eq("Add a secret")
    end

    it "pushes what is new once the dropped commit is dropped here too", :aggregate_failures do
      follow(local("push"), "drop")
      add("context/mine.md", "mine\n", "Add mine")
      local("push")
      expect(command).to have_exit_status(0)
      expect(log_of(bare)).to eq(["Add mine", "Add notes", "Seed the profile"])
    end
  end
end
