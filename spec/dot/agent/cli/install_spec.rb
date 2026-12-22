# frozen_string_literal: true

RSpec.describe Dot::Agent::CLI::Install, type: :aruba do
  include_context "with an install home"

  it { is_expected.to have_exit_status(0) }
  it { expect(File).to exist(File.join(agents, "skills", "tidy", "SKILL.md")) }
  it { expect(File).to be_executable(File.join(agents, "bin", "pr-review-labels")) }
  it { expect(File).to be_symlink(File.join(claude, "CLAUDE.md")) }
  it { expect(File).to be_symlink(File.join(home, "AGENTS.md")) }
  it { expect(File).to be_file(File.join(agents, "AGENTS.md")) }
  it { expect(File).to be_symlink(File.join(home, ".codex", "AGENTS.md")) }
  it { expect(File).to be_symlink(File.join(home, ".config", "opencode", "AGENTS.md")) }

  describe "when run with --no-setup" do
    let(:flags) { "--no-sources --no-setup" }

    it { expect(File).to exist(File.join(agents, "skills", "tidy", "SKILL.md")) }
    it { expect(File).not_to exist(File.join(claude, "CLAUDE.md")) }
  end

  describe "when run with --dry-run" do
    let(:flags) { "--no-sources --dry-run" }

    it { is_expected.to have_exit_status(0) }
    it { expect(File).not_to exist(agents) }
    it { is_expected.not_to have_output(/would install gems/) }
  end

  describe "when only skills are selected" do
    let(:flags) { "--no-sources --no-setup --skills" }

    it { is_expected.to have_exit_status(0) }
    it { expect(Dir).to exist(File.join(agents, "skills")) }
    it { expect(File).not_to exist(File.join(agents, "context")) }
  end

  # The profile lists every executable install puts on the
  # machine; nothing is installed on the gem's own say.
  describe "a profile that lists no executables" do
    let(:flags) { "" }
    let(:profile_config) { "executables: []\nsources: []\n" }

    it { is_expected.to have_exit_status(0) }
    # Whole words only: a checkout path such as /home/ci/openlanes/ is not an install.
    it { is_expected.not_to have_output(%r{gem install|(?<![\w/.-])(?:openlanes|agent-lock)(?![\w/.-])}) }
  end

  describe "a profile that lists an executable" do
    let(:flags) { "" }
    let(:marker) { File.join(home, "installed") }
    let(:profile_config) { "executables:\n  - name: sample-tool\n    exists: \"false\"\n    installer: touch #{marker}\nsources: []\n" }

    it { is_expected.to have_exit_status(0) }
    it("runs its installer") { expect(File).to exist(marker) }
  end

  # -y answers the one question install asks, after its work: whether to
  # commit and push the profile. A profile that is no git repository is
  # never asked about.
  describe "with -y" do
    let(:flags) { "--no-sources -y" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stderr).not_to include("your profile has") }
  end

  # The schema beside the configuration is the gem's, kept current by every
  # install, so an editor never checks a profile against an older release.
  describe "a profile whose schema copy is out of date" do
    let(:schema_copy) { File.join(home, ".config", "dot-agent", "profile", "config", "configuration.schema.json") }
    let(:existing) { { ".config/dot-agent/profile/config/configuration.schema.json" => "{}\n" } }

    it { expect(File.read(schema_copy)).to eq(File.read(Dot::Agent::Paths.default.config_schema)) }

    describe "under a dry run" do
      let(:flags) { "--no-sources --dry-run" }

      it { expect(File.read(schema_copy)).to eq("{}\n") }
    end
  end

  # Every refusal comes before any side effect, the schema copy included.
  [["when the configuration is refused", ""], ["when the configuration is refused, without sources", "--no-sources"]].each do |label, run_flags|
    describe label do
      let(:flags) { run_flags }
      let(:profile_config) { "sources:\n  - name: x\n" }
      let(:schema_copy) { File.join(home, ".config", "dot-agent", "profile", "config", "configuration.schema.json") }

      it { is_expected.not_to have_exit_status(0) }
      it { expect(File).not_to exist(schema_copy) }
    end
  end

  describe "the profile's instructions and context" do
    let(:existing) do
      { ".config/dot-agent/profile/config/AGENTS.md" => "# Personal\n\n## Pets\n\ncats\n",
        ".config/dot-agent/profile/context/about-me.md" => "# About\n" }
    end

    it { expect(File.read(File.join(agents, "AGENTS.md"))).to start_with(File.read(Dot::Agent::Paths.default.agents_md_source).rstrip) }
    it { expect(File.read(File.join(agents, "AGENTS.md"))).to end_with("# Personal\n\n## Pets\n\ncats\n") }
    it { expect(File.read(File.join(agents, "context", "about-me.md"))).to eq("# About\n") }
  end

  # Nothing may happen before the profile is known good: not an installer,
  # not a directory, not a link.
  [["no profile", ""], ["no profile, under a dry run", "--dry-run"], ["no profile, without sources", "--no-sources"]].each do |label, run_flags|
    describe "with #{label}" do
      let(:profile_config) { nil }
      let(:flags) { run_flags }

      it { is_expected.to have_exit_status(78) }
      it { is_expected.to have_output(%r{no profile at ~/\.config/dot-agent/profile; run `dota local generate REPO` .*`dota configure` .*then `dota install`; or `dota local clone REPO`}) }
      it { expect(Kernel).not_to have_received(:system) }
      it { expect(File).not_to exist(agents) }
      it { expect(File).not_to exist(claude) }
      it { expect(File).not_to exist(File.join(home, "AGENTS.md")) }
      it { expect(Dir.children(work)).to contain_exactly("skills", "plugins") }
    end
  end

  describe "with --overwrite over an AGENTS.md somebody edited" do
    let(:flags) { "--no-sources --agents-md --overwrite" }
    let(:existing) { { ".agents/AGENTS.md" => "edited by hand\n" } }

    it { is_expected.to have_exit_status(0) }
    it { expect(File.read(File.join(agents, "AGENTS.md"))).to start_with("#") }
    it { expect(Dir.children(agents).grep(/\AAGENTS\.md\.backup\.on\./).map { File.read(File.join(agents, it)) }).to eq(["edited by hand\n"]) }
  end

  describe "without --overwrite, over an AGENTS.md somebody edited" do
    let(:flags) { "--no-sources --agents-md" }
    let(:existing) { { ".agents/AGENTS.md" => "edited by hand\n" } }

    it { is_expected.to have_exit_status(0) }
    it { expect(File.read(File.join(agents, "AGENTS.md"))).to eq("edited by hand\n") }
    it { is_expected.to have_output(/--overwrite/) }
  end

  # --refetch does two things a plain run does not: it runs a command source
  # again, and it reruns the installer of an executable already here. Each is
  # read off a second run, with the flag and without it, so a flag that
  # reaches neither fails here.
  describe "a second run" do
    let(:log) { File.join(home, "ran.log") }
    let(:flags) { "" }
    let(:second_flags) { "" }
    let(:existing) do
      { "fetch.sh" => "echo fetched >> #{log}\nmkdir -p .claude/skills/made\nprintf -- '---\\nname: made\\n---\\n' > .claude/skills/made/SKILL.md\n" }
    end
    let(:profile_config) do
      "executables:\n  - name: present\n    exists: \"true\"\n    installer: echo reinstalled >> #{log}\n" \
        "sources:\n  - name: generated\n    type: command\n    install: sh #{File.join(home, "fetch.sh")}\n"
    end

    before { run_command_and_stop("dota install #{second_flags}", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it("fetches and installs nothing again") { expect(File.readlines(log, chomp: true).tally).to eq("fetched" => 1) }

    describe "with --refetch" do
      let(:second_flags) { "--refetch" }

      it { is_expected.to have_exit_status(0) }
      it("fetches the source and reruns the installer") { expect(File.readlines(log, chomp: true).tally).to eq("fetched" => 2, "reinstalled" => 1) }
    end
  end

  # install runs the profile's executable installers unless --no-executables.
  describe "with --no-executables and an executable in the profile" do
    let(:flags) { "--no-executables" }
    let(:marker) { File.join(home, "installed") }
    let(:profile_config) { "executables:\n  - name: sample-tool\n    exists: \"false\"\n    installer: touch #{marker}\nsources: []\n" }

    it { is_expected.to have_exit_status(0) }
    it("runs no installer") { expect(File).not_to exist(marker) }
  end

  # ~/.agents as a link is somebody's arrangement: refused, and nothing is written.
  describe "when ~/.agents is a symlink" do
    let(:flags) { "--no-sources" }
    let(:existing) { { "elsewhere/keep" => "mine\n" } }
    let(:existing_links) { { ".agents" => "elsewhere" } }

    it { is_expected.to have_exit_status(65) }
    it { expect(File.readlink(agents)).to eq("elsewhere") }
    it { expect(Dir.children(File.join(home, "elsewhere"))).to eq(%w[keep]) }
  end

  describe "with --profile somewhere else" do
    let(:profile_config) { nil }
    let(:elsewhere) { expand_path("elsewhere") }
    let(:existing) do
      { "../elsewhere/.dot-agent.yml" => "schema_version: 1\ntype: personal-profile\n",
        "../elsewhere/config/configuration.yml" => "sources: []\n",
        "../elsewhere/config/AGENTS.md" => "# From elsewhere\n" }
    end
    let(:flags) { "--no-sources --profile #{File.join(expand_path("."), "elsewhere")}" }

    it { is_expected.to have_exit_status(0) }
    it { expect(File.read(File.join(agents, "AGENTS.md"))).to end_with("# From elsewhere\n") }
  end
end
