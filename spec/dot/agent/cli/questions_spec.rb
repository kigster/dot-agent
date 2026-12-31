# frozen_string_literal: true

require_relative "../../../support/fake_gh"
require_relative "../../../support/fake_agents"
require_relative "../../../support/terminal_session"
require_relative "../checkout/profile_repository"

# Every question dota asks, on a real terminal: only an answer counts as one.
# `local clone` asks nothing; what `local generate` asks is in generate_questions_spec.
RSpec.describe "a question at a terminal" do # rubocop:disable RSpec/DescribeClass
  include_context "with a fake gh"

  let(:configuration) { File.join(profile, "config", "configuration.yml") }
  let(:arguments) { ["install"] }
  let(:question) { %r{push it to origin\? \(Y/n\)} }
  let(:session) { TerminalSession.new(world_environment, *arguments) }
  let(:bare) { ProfileRepository.create(root) }

  # @param directory [String]
  # @return [Array<String>] the subjects of its commits, newest first
  def log_of(directory) = HermeticGit.git(directory, "log", "--format=%s", "main").lines(chomp: true)

  # Every key a keyboard sends that answers nothing by itself.
  #
  # @return [Array<String>]
  def silent_keys
    control = (1..26).map(&:chr) - ["\x03", "\x04", "\n", "\r", "\x1A"]
    control + ["\0", "\x1C", "\x1D", "\x7F", "\e[A", "\e[B", "\e[C", "\e[D", "\e[H", "\e[F", "\e[5~", "\e[6~", "\e[3~", "\eOP"]
  end

  before do
    FileUtils.mkdir_p(File.dirname(profile))
    HermeticGit.git(root, "clone", "--quiet", bare, profile)
  end

  after { session.close }

  describe "install's offer to commit and push" do
    before do
      File.write(File.join(profile, "note.md"), "a note\n")
      session.wait_for(question)
    end

    { "Enter" => ["\r"], "y" => %W[y \r], "Y" => %W[Y \r], "yes" => %W[y e s \r] }.each do |name, keys|
      it "takes #{name} as a yes", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(0)
        expect(log_of(bare)).to eq(["Update my dot-agent profile", "Seed the profile"])
      end
    end

    { "Ctrl-D" => ["\x04"], "Ctrl-Z" => ["\x1A"], "y, then Ctrl-D" => %W[y \x04], "yes, then Ctrl-Z" => %W[y e s \x1A],
      "n" => %W[n \r], "a word that is no answer, then n" => %W[x \r n \r] }.each do |name, keys|
      it "does not take #{name} as a yes, and prints the commands", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(0)
        expect(session.seen).to include("to keep it, run:")
        expect([log_of(profile), log_of(bare)]).to all(eq(["Seed the profile"]))
      end
    end

    it "commits nothing on Ctrl-C", :aggregate_failures do
      expect(session.press("\x03").finish.exitstatus).to eq(130)
      expect(log_of(profile)).to eq(["Seed the profile"])
    end

    it "commits nothing when the terminal hangs up", :aggregate_failures do
      expect(session.hang_up.finish).not_to be_success
      expect(log_of(profile)).to eq(["Seed the profile"])
    end

    it "goes on waiting through every other key", :aggregate_failures do
      session.press_quickly(*silent_keys)
      expect(session).to be_running
      expect(log_of(profile)).to eq(["Seed the profile"])
    end
  end

  # No is the default.
  describe "local remove's question" do
    let(:arguments) { %w[local remove] }
    let(:question) { %r{Remove all of this\? \(y/N\)} }

    before { session.wait_for(question) }

    { "y" => %W[y \r], "yes" => %W[y e s \r] }.each do |name, keys|
      it "takes #{name} as a yes", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(0)
        expect(File).not_to exist(profile)
      end
    end

    { "Enter" => ["\r"], "Ctrl-D" => ["\x04"], "Ctrl-Z" => ["\x1A"], "y, then Ctrl-D" => %W[y \x04], "n" => %W[n \r] }.each do |name, keys|
      it "removes nothing on #{name}", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(0)
        expect(session.seen).to include("nothing was removed")
        expect(File).to exist(configuration)
      end
    end

    it "removes nothing on Ctrl-C", :aggregate_failures do
      expect(session.press("\x03").finish.exitstatus).to eq(130)
      expect(File).to exist(configuration)
    end

    it "removes nothing when the terminal hangs up, and goes on waiting before that", :aggregate_failures do
      session.press_quickly(*silent_keys)
      expect(session).to be_running
      expect(session.hang_up.finish).not_to be_success
      expect(File).to exist(configuration)
    end
  end

  # Enter, pressed while the install still ran, was no answer to a question
  # not yet on the screen.
  describe "keys pressed before the question" do
    let(:git_log) { File.join(root, "git.log") }
    let(:gate) { File.join(root, "gate") }
    let(:world_environment) { super().merge("PATH" => "#{File.join(root, "slow")}#{File::PATH_SEPARATOR}#{super().fetch("PATH")}") }

    before do
      File.write(File.join(profile, "note.md"), "a note\n")
      FileUtils.mkdir_p(File.join(root, "slow"))
      File.write(File.join(root, "slow", "git"), "#!/bin/sh\necho x >> #{git_log}\nuntil [ -f #{gate} ]; do sleep 0.05; done\nexec #{ProfileRepository::GIT} \"$@\"\n")
      File.chmod(0o755, File.join(root, "slow", "git"))
      Timeout.timeout(30) { sleep 0.05 until session && File.exist?(git_log) }
      session.press("\r", "y", "\r")
      FileUtils.touch(gate)
      session.wait_for(question)
    end

    it "answer nothing", :aggregate_failures do
      sleep 0.5
      expect(session).to be_running
      expect(log_of(profile)).to eq(["Seed the profile"])
    end
  end

  # The question, by the arguments that lead straight to it.
  { "which configuration to start from" => [[], /start from\?/], "which sources you want" => [["--flow", "manual"], /Which sources do you want\?/],
    "which agents you use" => [["--flow", "ruby"], /Which coding agents do you use\?/] }.each do |name, (flags, shown)|
    describe "configure's menu #{name}" do
      let(:arguments) { ["configure", *flags] }

      before do
        File.write(configuration, "agents: []\n")
        session.wait_for(shown)
      end

      { "Ctrl-D" => "\x04", "Ctrl-Z" => "\x1A" }.each do |key_name, key|
        it "stops at #{key_name}, writing nothing", :aggregate_failures do
          expect(session.press(key).finish.exitstatus).to eq(64)
          expect(session.seen).to include("the input ended before every question was answered")
          expect(File.read(configuration)).to eq("agents: []\n")
        end
      end

      it "writes nothing when the terminal hangs up", :aggregate_failures do
        expect(session.hang_up.finish).not_to be_success
        expect(File.read(configuration)).to eq("agents: []\n")
      end

      it "goes on waiting through every other key", :aggregate_failures do
        session.press_quickly(*silent_keys)
        expect(session).to be_running
        expect(File.read(configuration)).to eq("agents: []\n")
      end
    end
  end

  describe "configure, with two languages picked by the space bar" do
    let(:arguments) { %w[configure --no-context] }

    before do
      session.wait_for(/start from\?/).press(" ", "\e[B", " ", "\r")
      session.wait_for(/Which coding agents do you use\?/).press(" ", "\r")
      session.wait_for(/Add more sections/).press("\r")
    end

    it "installs what both of them do", :aggregate_failures do
      expect(session.finish.exitstatus).to eq(0)
      expect(File.read(configuration)).to include("ruby-marketplace", "pydantic", "name: claude")
      expect(File.read(File.join(profile, ".dota.customizations.yml"))).to include("flow:\n- ruby\n- python\n")
    end
  end

  describe "with an editor that leaves a mark" do
    let(:opened) { File.join(root, "opened") }
    let(:world_environment) { super().merge("EDITOR" => File.join(root, "editor"), "VISUAL" => "") }

    before do
      File.write(File.join(root, "editor"), "#!/bin/sh\ntouch #{opened}\n")
      File.chmod(0o755, File.join(root, "editor"))
      session.wait_for(question)
    end

    # No is the default.
    describe "configure's offer to add sections" do
      let(:arguments) { ["configure", "--flow", "minimal", "--no-context"] }
      let(:question) { %r{Add more sections in your editor\? \(y/N\)} }

      { "Ctrl-D" => ["\x04"], "Ctrl-Z" => ["\x1A"], "y, then Ctrl-D" => %W[y \x04], "Enter" => ["\r"], "n" => %W[n \r] }.each do |name, keys|
        it "opens nothing on #{name}, and keeps the configuration", :aggregate_failures do
          expect(session.press(*keys).finish.exitstatus).to eq(0)
          expect(File).not_to exist(opened)
          expect(File.read(configuration)).to include("sources:")
        end
      end
    end

    # Yes is the default, while a file is still to be written.
    describe "configure's offer to open the context files" do
      let(:arguments) { ["configure", "--answers", File.join(root, "whole.yml")] }
      let(:question) { %r{Open them one by one in your editor\? \(Y/n\)} }
      let(:answer_before) { |example| example.metadata.fetch(:answer_before, %W[n \r]) }
      let(:session) do
        File.write(File.join(root, "whole.yml"), "sources: []\n")
        super().tap { it.wait_for(/Add more sections/).press(*answer_before) }
      end

      { "Enter" => ["\r"], "y" => %W[y \r] }.each do |name, keys|
        it "opens them on #{name}", :aggregate_failures do
          expect(session.press(*keys).finish.exitstatus).to eq(0)
          expect(File).to exist(opened)
        end
      end

      { "Ctrl-D" => ["\x04"], "Ctrl-Z" => ["\x1A"], "y, then Ctrl-Z" => %W[y \x1A], "n" => %W[n \r] }.each do |name, keys|
        it "opens nothing on #{name}", :aggregate_failures do
          expect(session.press(*keys).finish.exitstatus).to eq(0)
          expect(File).not_to exist(opened)
          expect(log_of(profile)).to eq(["Seed the profile"])
        end
      end

      it "opens nothing when the terminal hangs up, and goes on waiting before that", :aggregate_failures do
        session.press_quickly(*silent_keys)
        expect(session).to be_running
        expect(session.hang_up.finish).not_to be_success
        expect(File).not_to exist(opened)
      end

      it "goes on waiting after a paste that holds more than the answer before it", :aggregate_failures, answer_before: ["n\r\r"] do
        expect(session).to be_running
        expect(File).not_to exist(opened)
      end
    end
  end

  # Two different skills of one name, as somebody has them before dota.
  #
  # @return [void]
  def write_two_skills
    { "claude" => "One", "codex" => "Two" }.each do |agent, what|
      FileUtils.mkdir_p(File.join(home, ".#{agent}/skills/tidy"))
      File.write(File.join(home, ".#{agent}/skills/tidy/SKILL.md"), "---\nname: tidy\ndescription: #{what}\n---\n\n#{agent} does it its own way.\n")
    end
  end

  describe "gather's question which skill to keep" do
    let(:arguments) { %w[local gather] }

    before do
      write_two_skills
      session.wait_for(/Which skill do you prefer to keep\?/)
    end

    { "Ctrl-D" => ["\x04"], "Ctrl-Z" => ["\x1A"], "b, then Ctrl-D" => %W[b \x04], "Ctrl-C" => ["\x03"] }.each do |name, keys|
      it "copies nothing on #{name}", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(130)
        expect(File).not_to exist(File.join(profile, "src/vendor"))
        expect(HermeticGit.git(profile, "status", "--porcelain")).to be_empty
      end
    end

    it "copies nothing when the terminal hangs up, and goes on waiting before that", :aggregate_failures do
      session.press_quickly(*silent_keys)
      expect(session).to be_running
      expect(session.hang_up.finish).not_to be_success
      expect(File).not_to exist(File.join(profile, "src/vendor"))
    end
  end

  describe "gather's offer to commit" do
    let(:arguments) { %w[local gather] }

    before do
      write_two_skills
      File.write(File.join(profile, "draft.md"), "not ready\n")
      session.wait_for(/Which skill do you prefer to keep\?/).press("b", "\r").wait_for(question)
    end

    { "Enter" => ["\r"], "y" => %W[y \r] }.each do |name, keys|
      it "commits what it copied on #{name}, and nothing else", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(0)
        expect(HermeticGit.git(bare, "show", "--name-only", "--format=", "main").lines(chomp: true))
          .to contain_exactly("config/configuration.yml", "src/vendor/skills/codex/tidy/SKILL.md")
      end
    end

    { "Ctrl-D" => ["\x04"], "y, then Ctrl-D" => %W[y \x04], "n" => %W[n \r] }.each do |name, keys|
      it "commits nothing on #{name}, and prints the commands", :aggregate_failures do
        expect(session.press(*keys).finish.exitstatus).to eq(0)
        expect(session.seen).to include("to keep it, run:")
        expect([log_of(profile), log_of(bare)]).to all(eq(["Seed the profile"]))
      end
    end
  end

  # No real agent can be reached: PATH is a folder with one fake in it.
  describe "purge's question" do
    let(:arguments) { %w[local purge --reset-my-environment] }
    let(:bin) { File.join(root, "agents-bin") }
    let(:world_environment) { super().merge("PATH" => bin) }
    let(:question) { %r{from claude\? \(y/N\)} }
    let(:second) { %r{from ~/.agents, which all agents share\? \(y/N\)} }
    let(:skills) { [".claude/skills/mine", ".agents/skills/shared"].map { File.join(home, it, "SKILL.md") } }

    before do
      FakeAgents.install(bin, "claude", listing: "[]")
      File.symlink(ProfileRepository::GIT, File.join(bin, "git")) # Bundler, in the environment of a spec, asks it for the gem's files
      File.write(configuration, "agents: [{name: claude}]\nsources: []\n")
      skills.each { FileUtils.mkdir_p(File.dirname(it)) && File.write(it, "---\nname: x\n---\n") }
    end

    describe "at the first agent" do
      before { session.wait_for(question) }

      { "Ctrl-D" => ["\x04"], "Ctrl-Z" => ["\x1A"], "y, then Ctrl-D" => %W[y \x04], "yes, then Ctrl-Z" => %W[y e s \x1A], "Ctrl-C" => ["\x03"] }.each do |name, keys|
        it "removes nothing on #{name}, and asks no more", :aggregate_failures do
          expect(session.press(*keys).finish.exitstatus).to eq(130)
          expect(session.seen).not_to match(second)
          expect(skills).to all(satisfy { File.exist?(it) })
        end
      end

      { "Enter" => ["\r"], "n" => %W[n \r], "a word that is no answer, then n" => %W[x \r n \r] }.each do |name, keys|
        it "takes #{name} for a no", :aggregate_failures do
          expect(session.press(*keys).wait_for(second).press("\r").finish.exitstatus).to eq(0)
          expect(session.seen).to include("nothing was removed")
          expect(skills).to all(satisfy { File.exist?(it) })
        end
      end

      it "removes nothing when the terminal hangs up, and goes on waiting before that", :aggregate_failures do
        session.press_quickly(*silent_keys)
        expect(session).to be_running
        expect(session.hang_up.finish).not_to be_success
        expect(skills).to all(satisfy { File.exist?(it) })
      end
    end

    describe "after a yes for the first agent" do
      before { session.wait_for(question).press("y", "\r").wait_for(second) }

      { "Ctrl-D" => ["\x04"], "y, then Ctrl-D" => %W[y \x04], "Ctrl-C" => ["\x03"] }.each do |name, keys|
        it "still removes nothing on #{name}", :aggregate_failures do
          expect(session.press(*keys).finish.exitstatus).to eq(130)
          expect(skills).to all(satisfy { File.exist?(it) })
        end
      end

      it "still removes nothing when the terminal hangs up", :aggregate_failures do
        expect(session.hang_up.finish).not_to be_success
        expect(skills).to all(satisfy { File.exist?(it) })
      end

      it "removes what got a yes, once every question is answered", :aggregate_failures do
        expect(skills).to all(satisfy { File.exist?(it) })
        expect(session.press("n", "\r").finish.exitstatus).to eq(0)
        expect(skills.map { File.exist?(it) }).to eq([false, true])
      end
    end

    # The list was not on the screen yet, so nobody can have agreed to it.
    describe "with y and Enter pressed before the list is shown" do
      let(:gate) { File.join(root, "gate") }

      before do
        File.write(File.join(bin, "claude"), "#!/bin/sh\necho x > #{root}/asked\nuntil [ -f #{gate} ]; do /bin/sleep 0.05; done\necho '[]'\n")
        Timeout.timeout(30) { sleep 0.05 until session && File.exist?(File.join(root, "asked")) }
        session.press("y", "\r", "y", "\r")
        FileUtils.touch(gate)
        session.wait_for(question)
      end

      it "waits for an answer", :aggregate_failures do
        sleep 0.5
        expect(session).to be_running
        expect(skills).to all(satisfy { File.exist?(it) })
      end
    end
  end
end
