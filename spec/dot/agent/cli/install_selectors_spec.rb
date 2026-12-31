# frozen_string_literal: true

# --[no-]skills, --[no-]plugins and --[no-]agents-md: none installs
# everything, --x only those parts, --no-x everything but those. The skills
# about dota itself go in with every one of them.
RSpec.describe Dot::Agent::CLI::Install, type: :aruba do
  include_context "with an install home"

  # @param rel [String] a path below the temp home
  # @return [String]
  def at(rel) = File.join(home, rel)

  describe "when run with --agents-md alone" do
    let(:flags) { "--agents-md" }

    it { is_expected.to have_exit_status(0) }
    it { expect(File.read(at(".agents/AGENTS.md"))).to start_with("#") }
    it { expect(%w[AGENTS.md .claude/CLAUDE.md .codex/AGENTS.md .config/agents/AGENTS.md].map { File.symlink?(at(it)) }).to all(be(true)) }
    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("AGENTS.md", "skills") }
    it { expect([at(".agents/skills"), at(".claude/skills")].map { Dir.children(it) }).to all(match_array(Dot::Agent::OwnSkills::NAMES)) }
    it { expect(File).not_to exist(File.join(work, "configuration.yml")) }
    it { expect(Kernel).not_to have_received(:system) }
    it { is_expected.not_to have_output(/Assembling/) }
  end

  describe "when run with --agents-md --skills" do
    let(:flags) { "--agents-md --skills --no-sources" }

    it { is_expected.to have_exit_status(0) }
    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("AGENTS.md", "skills") }
    it { expect(File).to be_symlink(at("AGENTS.md")) }
    it { expect(File).to be_symlink(at(".claude/skills")) }
  end

  describe "when run with --skills" do
    let(:flags) { "--skills --no-sources" }

    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("skills") }
    it { expect(File).not_to exist(at("AGENTS.md")) }
  end

  describe "when run with --plugins" do
    let(:flags) { "--plugins --no-sources" }

    it { is_expected.to have_exit_status(0) }
    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("plugins", "skills") }
  end

  describe "when run with --no-skills" do
    let(:flags) { "--no-skills --no-sources" }

    it { is_expected.to have_exit_status(0) }
    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("AGENTS.md", "bin", "context", "plugins", "skills") }
    it { expect(Dir.children(at(".agents/skills"))).to match_array(Dot::Agent::OwnSkills::NAMES) }
  end

  describe "when run with --no-plugins" do
    let(:flags) { "--no-plugins --no-sources" }

    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("AGENTS.md", "bin", "context", "skills") }
  end

  describe "when run with --no-agents-md" do
    let(:flags) { "--no-agents-md --no-sources" }

    it { is_expected.to have_exit_status(0) }
    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("bin", "context", "plugins", "skills") }
    it { expect(File).not_to exist(at("AGENTS.md")) }
    it { expect(File).to be_symlink(at(".claude/skills")) }
  end

  describe "when run with --no-skills --no-plugins" do
    let(:flags) { "--no-skills --no-plugins --no-sources" }

    it { expect(Dir.children(agents).reject { it.start_with?(".") }).to contain_exactly("AGENTS.md", "bin", "context", "skills") }
  end

  describe "when --skills and --no-plugins are mixed" do
    let(:flags) { "--skills --no-plugins --no-sources" }

    it { is_expected.to have_exit_status(2) }
    it { is_expected.to have_output(/--skills selects parts and --no-plugins leaves parts out/) }
    it { expect(File).not_to exist(agents) }
  end

  {
    "--agents-md" => [%r{~/.config/agents/AGENTS.md -> ../../.agents/AGENTS.md}, /would install gems|Assembling/],
    "--skills --no-sources" => [/selection: only --skills/, %r{~/AGENTS.md ->}],
    "--plugins --no-sources" => [/selection: only --plugins/, %r{~/AGENTS.md ->}],
    "--no-skills --no-sources" => [/selection: everything except --skills/, /skills <-/],
    "--no-plugins --no-sources" => [/selection: everything except --plugins/, /plugins <-/],
    "--no-agents-md --no-sources" => [/selection: everything except --agents-md/, /AGENTS.md ->/]
  }.each do |selectors, (shown, hidden)|
    describe "when run with #{selectors} --dry-run" do
      let(:flags) { "#{selectors} --dry-run" }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(shown) }
      it { is_expected.not_to have_output(hidden) }
      it { expect(File).not_to exist(agents) }
    end
  end

  # Links a person made, which still lead to a file, are somebody's decision:
  # a conflict in a real run and in a dry run alike, never repointed.
  ["--agents-md", "--agents-md --dry-run"].each do |selectors|
    describe "when ~/AGENTS.md reaches a file of its own through a dotfiles link and runs #{selectors}" do
      let(:flags) { selectors }
      let(:existing) { { "dotfiles/AGENTS.md" => "my own\n" } }
      let(:existing_links) { { "AGENTS.md" => "dotfiles/AGENTS.md" } }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(/conflicts 1/) }
      it { is_expected.to have_output(%r{~/AGENTS.md points at dotfiles/AGENTS.md, pass --overwrite to repoint it}) }
      it { expect(File.readlink(at("AGENTS.md"))).to eq("dotfiles/AGENTS.md") }
      it { expect(File.read(at("dotfiles/AGENTS.md"))).to eq("my own\n") }
    end

    # ~/.claude is a linked dotfiles directory, and CLAUDE.md in it links to
    # a file one level up from where it really sits, not from ~/.claude.
    describe "when ~/.claude is a linked directory whose CLAUDE.md links to a file beside it and runs #{selectors}" do
      let(:flags) { selectors }
      let(:existing) { { "dotfiles/mine.md" => "my own\n" } }
      let(:existing_links) { { ".claude" => "dotfiles/claude", "dotfiles/claude/CLAUDE.md" => "../mine.md" } }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(/conflicts 1/) }
      it { is_expected.to have_output(%r{~/.claude/CLAUDE.md points at ../mine.md, pass --overwrite to repoint it}) }
      it { expect(File.readlink(at("dotfiles/claude/CLAUDE.md"))).to eq("../mine.md") }
    end
  end

  describe "--help" do
    let(:flags) { "--help" }

    it { is_expected.to have_output(/--\[no-\]agents-md/) }
    it { is_expected.to have_output(/--\[no-\]skills/) }
  end
end
