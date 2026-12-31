# frozen_string_literal: true

RSpec.describe Dot::Agent::OwnSkills, type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:shipped) { File.read(File.expand_path("../../../resources/skills/dot-agent/SKILL.md", __dir__)) }
  let(:copy) { File.join(home, ".agents", "skills", "dot-agent") }
  let(:skill) { File.join(copy, "SKILL.md") }
  let(:record) { File.read(File.join(home, ".agents", ".dot-agent-installed.csv")) }
  let(:backups) { Dir.glob(File.join(home, ".agents", ".backups", "skills", "dot-agent*", "SKILL.md")) }
  let(:configuration) { "agents:\n  - name: claude\n    exists: \"true\"\n    installer: \"true\"\n" }
  let(:agents) { %w[.claude .codex .config/amp .config/opencode .grok .pi/agent .gemini] }
  let(:folders) { %w[.claude .codex .config/amp .config/opencode .grok .pi/agent .gemini/config] }
  let(:setup) { nil }

  before do
    install_profile(home, configuration)
    { "HOME" => home, "XDG_CONFIG_HOME" => "", "CODEX_HOME" => "", "GROK_HOME" => "", "PI_CODING_AGENT_DIR" => "",
      "CLAUDE_DIR" => "", "AGENTS_DIR" => "", "DOT_AGENT_ROOT" => "" }.each { |name, value| set_environment_variable(name, value) }
    FileUtils.mkdir_p(agents.map { File.join(home, it) })
    setup
    run_command_and_stop("dota #{arguments}", fail_on_error: false)
  end

  # @param folder [String] an agent's own, relative to the home directory
  # @return [String, nil] the skill as that agent reads it
  def read_by(folder)
    file = File.join(home, folder, "skills", "dot-agent", "SKILL.md")
    File.read(file) if File.file?(file)
  end

  ["install", "install --agents-md", "install --plugins", "install --no-skills", "agents install claude"].each do |line|
    describe "dota #{line}, with a profile that lists no skill" do
      let(:arguments) { line }

      it "puts the skill into ~/.agents and every agent's folder", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(File.read(skill)).to eq(shipped)
        expect(folders.to_h { [it, read_by(it)] }).to eq(folders.to_h { [it, shipped] })
        expect(folders.map { Dir.children(File.join(home, it, "skills")) & described_class::NAMES }).to all(match_array(described_class::NAMES))
      end
    end
  end

  describe "the skills in the gem" do
    let(:arguments) { "version" }
    let(:front) do
      described_class::NAMES.to_h do |name|
        [name, YAML.safe_load(File.read(File.expand_path("../../../resources/skills/#{name}/SKILL.md", __dir__))[/\A---\n(.*?)^---$/m, 1])]
      end
    end

    it("answer to their folder's name") { expect(front.map { |name, matter| matter["name"] == name }).to all(be(true)) }

    it "leave a slash command to the person who types it, and dot-agent to the agent" do
      expect(front.reject { |_, matter| matter["disable-model-invocation"] }.keys).to eq(%w[dot-agent])
    end
  end

  describe "a profile with the bundled source" do
    let(:configuration) { "sources:\n  - name: bundled\n    type: skills\n    bundled: true\n" }
    let(:arguments) { "install" }

    it "gets them once, and not from that source", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(command.stderr.scan("skills/dota-list").size).to eq(command.stderr.scan("skills/dota-refresh").size)
      expect(command.stderr).not_to include("skills/dot-agent <- bundled")
      expect(read_by(".claude")).to eq(shipped)
    end
  end

  describe "a second install" do
    let(:arguments) { "install" }
    let(:setup) { run_command_and_stop("dota install") }

    it "changes nothing, and keeps the skill no source supplies", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(command.stderr).to include("skills/dot-agent already up to date")
      expect(File.read(skill)).to eq(shipped)
    end
  end

  describe "an agent that is not on this machine" do
    let(:arguments) { "install" }
    let(:agents) { %w[.claude] }

    it("gets no folder") { expect(%w[.grok .pi .config/amp].select { File.exist?(File.join(home, it)) }).to be_empty }
  end

  describe "--no-setup" do
    let(:arguments) { "install --no-setup" }

    it("copies the skill and links nothing") { expect([File.exist?(skill), read_by(".codex")]).to eq([true, nil]) }
  end

  describe "--dry-run" do
    let(:arguments) { "install -n" }

    it "says so and writes nothing", :aggregate_failures do
      expect(command.stderr).to include("skills/dot-agent new", "~/.codex/skills/dot-agent ->")
      expect(File).not_to exist(File.join(home, ".agents"))
      expect(read_by(".codex")).to be_nil
    end
  end

  describe "a copy that an older gem installed" do
    let(:arguments) { "install" }
    let(:setup) do
      run_command_and_stop("dota install")
      File.write(skill, "older")
      paths = Dot::Agent::Paths.default(env: {}, home:)
      Dot::Agent::InstallRecord.load(paths).tap { it.add(copy) }.save
    end

    it("follows the gem") { expect(File.read(skill)).to eq(shipped) }
  end

  describe "a copy somebody edited" do
    let(:flags) { "" }
    let(:arguments) { "install #{flags}" }
    let(:setup) do
      run_command_and_stop("dota install")
      File.write(skill, "mine")
    end

    it "is left alone, and said so", :aggregate_failures do
      expect(command.stderr).to include("skills/dot-agent was edited, left alone")
      expect(File.read(skill)).to eq("mine")
    end

    context "with --overwrite" do
      let(:flags) { "--overwrite" }

      it("is saved aside and replaced") { expect([File.read(skill), backups.map { File.read(it) }]).to eq([shipped, ["mine"]]) }
    end
  end

  describe "an unrecorded copy that is the shipped one" do
    let(:arguments) { "install" }
    let(:setup) { FileUtils.mkdir_p(File.dirname(copy)) && FileUtils.cp_r(File.expand_path("../../../resources/skills/dot-agent", __dir__), copy) }

    it("is recorded as found, not as dota's") { expect(record).to match(%r{skills/dot-agent/SKILL\.md.*unknown}) }
  end

  describe "an agent's skills folder that is a link" do
    let(:arguments) { "install" }
    let(:target) { File.join(home, "dotfiles") }
    let(:setup) do
      FileUtils.mkdir_p(target)
      File.symlink(target, File.join(home, ".codex", "skills"))
    end

    it "is left alone when it leads elsewhere", :aggregate_failures do
      expect(command.stderr).to include("so the skills about dota are not linked there")
      expect(Dir.children(target)).to be_empty
    end

    context "when it leads to ~/.agents/skills" do
      let(:target) { File.join(home, ".agents", "skills") }

      it "needs no link of its own", :aggregate_failures do
        expect(read_by(".codex")).to eq(shipped)
        expect(File).not_to be_symlink(copy)
      end
    end
  end

  describe "a ~/.agents/skills that is a link" do
    let(:arguments) { "agents install claude" }
    let(:setup) do
      FileUtils.mkdir_p([File.join(home, ".agents"), File.join(home, "elsewhere")])
      File.symlink(File.join(home, "elsewhere"), File.join(home, ".agents", "skills"))
    end

    it("gets nothing written through it") { expect(Dir.children(File.join(home, "elsewhere"))).to be_empty }
  end

  describe "the record" do
    let(:arguments) { "install" }

    it("names every link, so that `local remove` takes them off") { expect(folders.reject { record.include?("#{it}/skills") }).to be_empty }
  end
end
