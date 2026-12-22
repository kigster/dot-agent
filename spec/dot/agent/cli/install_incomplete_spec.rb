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
