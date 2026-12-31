# frozen_string_literal: true

require "fileutils"
require "yaml"

# `configure` writing the configuration, with nobody at a terminal: the
# flows, the answers file and -y. The questions at a terminal are in
# spec/dot/agent/configure_write_spec.rb.
RSpec.describe Dot::Agent::CLI::Configure, "#walk", type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:profile) { File.join(home, ".config", "dot-agent", "profile") }
  let(:config_file) { File.join(profile, "config", "configuration.yml") }
  let(:configuration) { YAML.safe_load_file(config_file) }
  let(:instructions) { File.join(profile, "config", "AGENTS.md") }
  let(:saved) { YAML.safe_load_file(File.join(profile, ".dota.customizations.yml")) }
  let(:example) { YAML.safe_load_file(Dot::Agent::Paths.default.example_config) }
  let(:flags) { "" }
  let(:answers) { nil }
  # Anything a group needs done to the profile before the command runs.
  let(:prepare) { nil }

  # @return [Array<String>] the names of the configured sources
  def source_names = configuration.fetch("sources").map { it.fetch("name") }

  before do
    FileUtils.mkdir_p(File.join(profile, "config"))
    File.write(File.join(profile, ".dot-agent.yml"), "schema_version: 1\ntype: personal-profile\n")
    File.write(instructions, "# Personal instructions\n\nAlways write tests.\n")
    File.write(expand_path("answers.yml"), answers) if answers
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "VISUAL" => "", "EDITOR" => "" }
      .each { |name, value| set_environment_variable(name, value) }
    prepare
    run_command_and_stop("dota configure #{flags}", fail_on_error: false)
  end

  describe "with nobody at a terminal and nothing to go on" do
    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("-y", "--flow ruby, python, javascript, rust, go, cpp, claude-code, codex, gemini-neon, minimal or curated", "--answers FILE") }
    it("suggests no flow that would ask") { expect(command.stderr).not_to include("manual") }
    it { expect(File).not_to exist(config_file) }
  end

  describe "without a profile" do
    let(:prepare) { FileUtils.rm_rf(profile) }
    let(:flags) { "-y" }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("no profile at", "dota local generate REPO") }
  end

  describe "-y" do
    let(:flags) { "-y" }

    it { is_expected.to have_exit_status(0) }
    it("writes the shipped configuration as it is") { expect(configuration).to eq(example) }
    it { expect(File.read(config_file)).to start_with("# yaml-language-server: $schema=./configuration.schema.json") }
    it { expect(File).to exist(File.join(profile, "config", "configuration.schema.json")) }
    it("saves no answers, since it answered nothing") { expect(File).not_to exist(File.join(profile, ".dota.customizations.yml")) }
    it { expect(File.read(instructions)).to start_with("# Personal instructions\n\nAlways write tests.\n\n## Tools this profile installs\n") }
    it { expect(File.read(instructions)).to include("alock acquire", "openlanes") }
    it("opens no editor without a terminal") { expect(command.stderr).not_to include("is valid") }

    describe "and then -y again" do
      before { run_command_and_stop("dota configure -y", fail_on_error: false) }

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stderr).to include("already holds this configuration") }
      it("backs nothing up") { expect(Dir.glob(File.join(profile, "config", "configuration.yml.backup.on.*"))).to be_empty }
    end

    describe "and then --flow minimal" do
      before { run_command_and_stop("dota configure --flow minimal", fail_on_error: false) }

      it { expect(saved).to include("flow" => "minimal", "agents" => []) }

      it { is_expected.to have_exit_status(0) }
      it { expect(configuration).to include("sources" => [], "executables" => [], "agents" => []) }
      it { expect(File.read(instructions)).to eq("# Personal instructions\n\nAlways write tests.\n") }
      it { expect(command.stderr).to include("saved the configuration that was there as configuration.yml.backup.on.") }
      it { expect(Dir.glob(File.join(profile, "config", "configuration.yml.backup.on.*")).map { YAML.safe_load_file(it) }).to eq([example]) }
    end

    describe "and then --flow manual -y, which takes the saved answers" do
      before do
        File.write(File.join(profile, ".dota.customizations.yml"), "sources:\n  google-cloud-data: drop\nagents: [codex]\n")
        run_command_and_stop("dota configure --flow manual -y", fail_on_error: false)
      end

      it { is_expected.to have_exit_status(0) }
      it { expect(source_names).to eq(%w[bundled private-skills private-plugins]) }
      it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[codex]) }
    end
  end

  describe "-y over the answers of a manual walk" do
    let(:flags) { "-y" }
    let(:manual) { "flow: manual\nsources:\n  google-cloud-data: drop\n" }
    let(:prepare) { File.write(File.join(profile, ".dota.customizations.yml"), manual) }

    it { is_expected.to have_exit_status(0) }
    it("leaves them as they were") { expect(File.read(File.join(profile, ".dota.customizations.yml"))).to eq(manual) }
  end

  describe "over a configuration with a source added by hand" do
    let(:flags) { "--flow curated" }
    let(:prepare) do
      File.write(config_file, YAML.dump(example.merge("sources" => [{ "name" => "mine", "type" => "skills", "local" => "src/skills" }])))
    end

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stderr).to include("sections the shipped one does not: sources/mine", "they stay only in ~/.config/dot-agent/profile/config/configuration.yml.backup.on.") }
  end

  describe "--flow curated" do
    let(:flags) { "--flow curated" }

    it { is_expected.to have_exit_status(0) }
    it { expect(configuration).to eq(example) }
  end

  Dot::Agent::Configure::Starting::NAMES.each do |name|
    describe "--flow #{name}" do
      let(:flags) { "--flow #{name}" }
      let(:shipped) { YAML.safe_load_file(File.join(Dot::Agent::Paths.default.starting_configurations, "#{name}.yml")) }

      it { is_expected.to have_exit_status(0) }
      it("writes it as it ships") { expect(configuration).to eq(shipped) }
      it { expect(saved).to eq("flow" => name, "agents" => shipped.fetch("agents").map { it.fetch("name") }) }
    end
  end

  describe "--flow gemini-neon, which cannot choose the model itself" do
    let(:flags) { "--flow gemini-neon" }

    it { expect(command.stderr).to include("agy starts on Gemini Neon when your plan includes it", "/model") }
  end

  describe "--flow ruby and then --flow python" do
    let(:flags) { "--flow ruby" }

    before { run_command_and_stop("dota configure --flow python", fail_on_error: false) }

    it { is_expected.to have_exit_status(0) }
    it { expect(source_names).to eq(%w[bundled astral pydantic private-skills]) }
    it { expect(command.stderr).to include("saved the configuration that was there") }
    it("takes nothing it shipped itself for something added by hand") { expect(command.stderr).not_to include("sections the shipped one does not") }
  end

  %w[ruby curated].each do |name|
    describe "--flow #{name} after a run that chose agents" do
      let(:flags) { "--flow #{name}" }
      let(:prepare) { File.write(File.join(profile, ".dota.customizations.yml"), "flow: manual\nagents: [codex]\n") }

      it("keeps them") { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[codex]) }
      it { expect(saved).to include("agents" => %w[codex]) }
      it { expect(command.stderr).to include("keeping the coding agents you chose before: codex") }

      describe "with -y" do
        let(:flags) { "--flow #{name} -y" }

        it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[codex]) }
      end

      describe "with an answers file that names none" do
        let(:flags) { "--flow #{name} --answers #{expand_path("answers.yml")}" }
        let(:answers) { "agents: []\n" }

        it { expect(configuration.fetch("agents")).to eq([]) }
      end
    end
  end

  describe "--flow ruby -n" do
    let(:flags) { "--flow ruby -n" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stderr).to include("dry run: nothing written", "name: ruby-marketplace") }
    it { expect(File).not_to exist(config_file) }
  end

  describe "--answers that name a starting configuration and the agents" do
    let(:flags) { "--answers #{expand_path("answers.yml")}" }
    let(:answers) { "flow: python\nagents: [claude, antigravity]\n" }

    it { is_expected.to have_exit_status(0) }
    it { expect(source_names).to include("astral") }
    it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[claude antigravity]) }
    it { expect(saved).to eq("flow" => "python", "agents" => %w[claude antigravity]) }
  end

  { "--flow ruby,python" => "agents: []\n", "" => "flow: [ruby, python]\nagents: []\n" }.each do |flow, body|
    describe "two languages, from #{flow.empty? ? "the answers file" : flow}" do
      let(:flags) { "--answers #{expand_path("answers.yml")} #{flow}" }
      let(:answers) { body }

      it "writes what both of them install", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(File.read(config_file)).to include("ruby-marketplace", "pydantic", "ruby-cli-tools|rails-credentials-structure|python-conventions")
      end
    end
  end

  describe "--answers for the blocks of the complete configuration, with --flow ruby" do
    let(:flags) { "--answers #{expand_path("answers.yml")} --flow ruby" }
    let(:answers) { "sources:\n  bundled: drop\n" }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("ruby is a configuration of its own", "manual, curated or minimal") }
    it { expect(File).not_to exist(config_file) }
  end

  describe "--flow manual with nobody at a terminal" do
    let(:flags) { "--flow manual" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("nobody at a terminal to answer") }
    it { expect(File).not_to exist(config_file) }
  end

  describe "--answers" do
    let(:flags) { "--answers #{expand_path("answers.yml")}" }
    let(:answers) do
      "flow: curated\nsources:\n  google-cloud-data: unfilter\n  private-plugins: false\n" \
        "skills:\n  postgres-lax: drop\n  postgres-strict: drop\nexecutables:\n  openlanes: drop\nagents: [claude, opencode]\n"
    end
    let(:google) { configuration.fetch("sources").find { it["name"] == "google-cloud-data" } }
    let(:bundled) { configuration.fetch("sources").find { it["name"] == "bundled" } }

    it { is_expected.to have_exit_status(0) }
    it { expect(source_names).to eq(%w[bundled google-cloud-data private-skills]) }
    it("removes the filters it was asked to") { expect(google).not_to include("include_skills") }
    it { expect(bundled).to include("exclude_skills" => "/\\A(?:postgres-lax|postgres-strict)\\z/") }
    it { expect(configuration.fetch("executables").map { it.fetch("name") }).to eq(%w[agent-lock]) }
    it { expect(configuration.fetch("agents").first).to eq("name" => "claude", "exists" => "command -v claude", "installer" => "curl -fsSL https://claude.ai/install.sh | bash") }
    it { expect(configuration.fetch("agents").map { it.fetch("name") }).to eq(%w[claude opencode]) }
    it { expect(saved).to include("flow" => "curated", "agents" => %w[claude opencode]) }
    it { expect(saved.fetch("sources")).to include("google-cloud-data" => "unfilter", "private-plugins" => "drop") }
    it { expect(File.read(instructions)).not_to include("openlanes") }
  end

  describe "--answers with a whole configuration" do
    let(:flags) { "--answers #{expand_path("answers.yml")}" }
    let(:answers) { "sources:\n  - name: mine\n    type: skills\n    local: src/skills\n" }

    it { is_expected.to have_exit_status(0) }
    it { expect(configuration).to eq("sources" => [{ "name" => "mine", "type" => "skills", "local" => "src/skills" }]) }
    it("saves no answers") { expect(File).not_to exist(File.join(profile, ".dota.customizations.yml")) }
  end

  {
    "a configuration that breaks the schema" => ["sources:\n  - name: mine\n    type: skills\n    local: ../elsewhere\n", /breaks the schema/],
    "a list" => ["- curated\n", /expected a mapping of answers/],
    "a key it does not know" => ["bundled: true\n", /answers: bundled: expected flow/],
    "a source the configuration does not ship" => ["sources:\n  nowhere: keep\n", /sources: nowhere: the shipped configuration has no such sources/],
    "a choice a block does not take" => ["sources:\n  bundled: unfilter\n", /"unfilter" is not one of keep, drop/],
    "an agent it does not know" => ["agents: [eliza]\n", /agents: eliza: expected some of claude/],
    "a flow it does not know" => ["flow: maximal\n", /flow: "maximal": "maximal": expected some of ruby, python,.* minimal, curated, manual/],
    "the flow that used to be called custom" => ["flow: custom\n", /flow: "custom": "custom": expected some of/],
    "a flow that is empty" => ["flow: [ruby, null]\n", /nil: expected some of/],
    "a flow that is false" => ["flow: false\n", /false: expected some of/],
    "an agent that is empty" => ["agents: [null]\n", /agents: nil: expected some of/],
    "flows that do not go together" => ["flow: [ruby, manual]\n", /manual is a whole configuration/],
    "a mapping where a list of agents goes" => ["agents: {claude: true}\n", /agents: expected a list/],
    "a list where a mapping of skills goes" => ["skills: [a]\n", /skills: expected a mapping/]
  }.each do |what, (body, message)|
    describe "--answers with #{what}" do
      let(:flags) { "--answers #{expand_path("answers.yml")} --flow curated" }
      let(:answers) { body }

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to match(message) }
      it { expect(File).not_to exist(config_file) }
    end
  end

  describe "--answers with a file that is not there" do
    let(:flags) { "--answers #{expand_path("nowhere.yml")}" }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("nowhere.yml") }
  end

  describe "--dry-run" do
    let(:flags) { "-y --dry-run" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stderr).to include("dry run: nothing written", "name: google-cloud-data") }
    it { expect(File).not_to exist(config_file) }
    it { expect(File.read(instructions)).to eq("# Personal instructions\n\nAlways write tests.\n") }
  end

  describe "the context files with nobody at a terminal" do
    let(:flags) { "--flow minimal" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stderr).to include("nobody at a terminal, so your context files were not opened") }

    describe "and --no-context" do
      let(:flags) { "--flow minimal --no-context" }

      it { expect(command.stderr).not_to include("context files") }
    end
  end

  describe "--edit --context" do
    let(:flags) { "--edit --context" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("--edit opens the configuration alone") }
  end

  describe "with saved answers an older release wrote" do
    let(:flags) { "--flow manual -y" }
    let(:prepare) { File.write(File.join(profile, ".dota.customizations.yml"), "sources:\n  retired: keep\n  bundled: drop\n") }

    it { is_expected.to have_exit_status(0) }
    it("keeps what still fits") { expect(source_names).not_to include("bundled") }
  end

  describe "with saved answers that are not a mapping" do
    let(:flags) { "--flow manual -y" }
    let(:prepare) { File.write(File.join(profile, ".dota.customizations.yml"), "- nonsense\n") }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stderr).to include("ignoring the saved answers") }
    it { expect(configuration).to eq(example) }
  end
end
