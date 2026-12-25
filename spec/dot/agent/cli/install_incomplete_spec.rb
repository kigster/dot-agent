# frozen_string_literal: true

# A part that failed fails the run, after everything else was installed.
RSpec.describe Dot::Agent::CLI::Install, type: :aruba do
  include_context "with an install home"

  let(:flags) { "" }
  let(:copied) { File.join(agents, "skills", "markdown-conventions", "SKILL.md") }
  let(:bundled) { "  - name: mine\n    type: skills\n    bundled: true\n    include_skills: /\\Amarkdown-conventions\\z/\n" }
  let(:profile_config) { "sources:\n#{failing}#{bundled}" }

  {
    "a clone" => ["  - name: broken\n    type: skills\n    repo: /no/such/repository\n", "sources: broken"],
    "a command" => ["  - name: broken\n    type: command\n    install: \"false\"\n", "sources: broken"],
    "a command that writes nothing" => ["  - name: broken\n    type: command\n    install: \"true\"\n", "sources: broken"],
    "a command that does not exist" => ["  - name: broken\n    type: command\n    install: no-such-command\n", "sources: broken"]
  }.each do |part, (yaml, named)|
    describe "when #{part} fails" do
      let(:failing) { yaml }

      it { is_expected.to have_exit_status(1) }
      it { expect(command.stderr).to include("dota: the install is incomplete: #{named}") }
      it("installs the rest") { expect(File).to exist(copied) }
      it("links the rest") { expect(File).to be_symlink(File.join(claude, "skills")) }

      describe "in a dry run" do
        let(:flags) { "-n" }

        it { is_expected.to have_exit_status(0) }
      end
    end
  end

  describe "when an agent's and an executable's installer fail" do
    let(:profile_config) do
      "agents:\n  - name: agent-x\n    installer: exit 3\nexecutables:\n  - name: tool-x\n    installer: exit 4\nsources:\n#{bundled}"
    end

    it { is_expected.to have_exit_status(1) }
    it { expect(command.stderr).to include("the install is incomplete: installers: agent-x, tool-x") }
    it("installs the rest") { expect(File).to exist(copied) }
  end

  # Every ✗ fails the run, whatever kind of source printed it.
  {
    "a filter of a local source takes too long" => ["  - name: slow\n    type: skills\n    local: src/skills\n    include_skills: /\\A(a+)+\\1\\z/\n", "sources: slow"],
    "a filter of the bundled source takes too long" => ["  - name: slow\n    type: skills\n    bundled: true\n    include_skills: /\\A([a-z-]+)+\\1!\\z/\n", "sources: slow"],
    "a local source holds no skill" => ["  - name: empty\n    type: skills\n    local: src/plugins\n", "sources: empty"],
    "a local source holds no plugin" => ["  - name: empty\n    type: plugins\n    local: src/plugins\n", "sources: empty"],
    "two skills have one name" => ["  - name: twice\n    type: skills\n    local: src/twice\n", "sources: twice"]
  }.each do |what, (yaml, named)|
    describe "when #{what}" do
      let(:failing) { yaml }
      let(:existing) do
        source = ".config/dot-agent/profile/src"
        { "#{source}/skills/#{"a" * 40}!/SKILL.md" => "x", "#{source}/plugins/README.md" => "x",
          "#{source}/twice/one/dup/SKILL.md" => "1", "#{source}/twice/two/dup/SKILL.md" => "2" }
      end

      it "installs the rest", :aggregate_failures do
        expect(command).to have_exit_status(1)
        expect(command.stderr).to match(/✗ .*dota: the install is incomplete: #{named}/m)
        expect(File).to exist(copied)
      end

      describe "in a dry run" do
        let(:flags) { "-n" }

        it { is_expected.to have_exit_status(1) }
      end
    end
  end

  describe "when a local folder is still as the profile template has it" do
    let(:failing) { "  - name: mine-later\n    type: skills\n    local: src/skills\n" }
    let(:existing) { { ".config/dot-agent/profile/src/skills/.gitkeep" => "" } }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output(%r{· mine-later: src/skills is empty}) }

    describe "and Finder has opened it" do
      let(:existing) { super().merge(".config/dot-agent/profile/src/skills/.DS_Store" => "x") }

      it { is_expected.to have_exit_status(0) }
    end
  end

  describe "when a filter leaves nothing of a source" do
    let(:failing) { "  - name: none\n    type: skills\n    bundled: true\n    include_skills: /nothing-like-this/\n" }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output(/· none: include_skills .* skipped/) }
  end

  describe "when the push of the profile fails too" do
    let(:flags) { "-y" }
    let(:failing) { "  - name: broken\n    type: skills\n    repo: /no/such/repository\n" }
    let(:profile) { File.join(home, ".config", "dot-agent", "profile") }

    before do
      HermeticGit.git(profile, "init", "-q", "-b", "main")
      HermeticGit.commit_all(profile)
      HermeticGit.git(profile, "remote", "add", "origin", "/no/such/remote")
      run_command_and_stop("dota install -y", fail_on_error: false)
    end

    it "exits 1, and ends by naming both the source and the push", :aggregate_failures do
      expect(command).to have_exit_status(1)
      expect(command.stderr.lines.last(12).join).to include("dota: the install is incomplete: sources: broken", "git could not push your profile")
    end
  end

  describe "when what is missing was left out on purpose" do
    let(:flags) { "--no-executables" }
    let(:failing) { "  - name: skipped\n    type: command\n    install: \"false\"\n" }

    it { is_expected.to have_exit_status(0) }
  end

  describe "when an entry only says that a tool should be here" do
    let(:profile_config) { "agents:\n  - name: agent-x\nsources:\n#{bundled}" }

    it { is_expected.to have_exit_status(0) }
  end
end
