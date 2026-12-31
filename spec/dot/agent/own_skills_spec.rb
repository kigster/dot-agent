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

    it "have a help screen for /github-complete that names each way to call it" do
      help = File.read(File.expand_path("../../../resources/skills/github-complete/SKILL.md", __dir__))[/^### The help screen\n\n```text\n(.*?)^```$/m, 1]
      expect(help.lines.first.chomp).to eq("/github-complete #{front.fetch("github-complete")["argument-hint"]}")
    end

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

      it("is only said to be replaced in a dry run") do
        File.write(skill, "mine again")
        run_command_and_stop("dota install --overwrite -n")
        expect(File.read(skill)).to eq("mine again")
      end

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

    it "gets nothing written through it, and no agent a link that leads nowhere", :aggregate_failures do
      expect(Dir.children(File.join(home, "elsewhere"))).to be_empty
      expect(folders.select { File.exist?(File.join(home, it, "skills")) }).to be_empty
    end

    it("promises no link in a dry run") do
      run_command_and_stop("dota agents install claude -n")
      expect(last_command_started.stderr).not_to include("skills/dot-agent ->")
    end
  end

  describe "a ~/.agents that is a link" do
    let(:arguments) { "agents install claude" }
    let(:setup) do
      FileUtils.mkdir_p(File.join(home, "dotfiles"))
      File.symlink(File.join(home, "dotfiles"), File.join(home, ".agents"))
    end

    it "gets nothing written through it, the record included", :aggregate_failures do
      expect(command.stderr).to include(".agents is a symlink, so the skills about dota are not put there")
      expect(Dir.children(File.join(home, "dotfiles"))).to be_empty
    end
  end

  # @param link [String] relative to the home directory
  # @return [String] the folder it now leads to, which holds what was there
  def move_to_dotfiles(link)
    target = File.join(home, "dotfiles", File.basename(link))
    FileUtils.mkdir_p([File.dirname(target), File.join(home, link)])
    FileUtils.mv(File.join(home, link), target)
    File.symlink(target, File.join(home, link))
    target
  end

  { ".codex" => %w[.codex], ".config" => %w[.config/amp .config/opencode], ".gemini/config" => %w[.gemini/config] }.each do |link, left_out|
    describe "a ~/#{link} that is a link" do
      let(:arguments) { "install --overwrite" }
      let(:setup) { move_to_dotfiles(link) }

      it "gets nothing written through it, and says so once", :aggregate_failures do
        expect(command.stderr.scan("/#{link} is a symlink to").size).to eq(1)
        expect(left_out.select { File.exist?(File.join(home, it, "skills")) }).to be_empty
        expect(read_by(".claude")).to eq(shipped)
      end
    end
  end

  describe "an agent whose folder cannot be written" do
    let(:arguments) { "install" }
    let(:setup) { File.write(File.join(home, ".codex", "skills"), "a file") }

    it "keeps no other agent from its links, and fails the run", :aggregate_failures do
      expect(command).to have_exit_status(1)
      expect(command.stderr).to match(%r{✗ .*/\.codex/skills: }).and include("could not be linked into")
      expect((folders - [".codex"]).map { read_by(it) }).to all(eq(shipped))
    end
  end

  describe "a link of the person's own in an agent's folder" do
    let(:arguments) { "install" }
    let(:link) { File.join(home, ".codex", "skills", "dota-list") }
    let(:mine) { File.join(home, "mine") }
    let(:setup) do
      FileUtils.mkdir_p([mine, File.dirname(link)])
      File.symlink(mine, link)
    end

    it("stays as it is") { expect(File.readlink(link)).to eq(mine) }

    context "with --overwrite" do
      let(:arguments) { "install --overwrite" }

      it("leads to dota's skill") { expect(File.realpath(link)).to eq(File.realpath(File.join(home, ".agents", "skills", "dota-list"))) }
    end
  end

  describe "a skill of the same name in the profile" do
    let(:configuration) { "sources:\n  - name: own\n    type: skills\n    local: src/skills\n" }
    let(:arguments) { "install" }
    let(:source) { File.join(home, ".config", "dot-agent", "profile", "src", "skills", "dot-agent") }
    let(:setup) do
      FileUtils.mkdir_p(source)
      File.write(File.join(source, "SKILL.md"), "the team's")
    end

    it "wins, and is said to", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(command.stderr).to include("skills/dot-agent is left to own, a source in your profile")
      expect(File.read(skill)).to eq("the team's")
      expect(File).to exist(File.join(home, ".agents", "skills", "dota-list", "SKILL.md"))
    end

    ["install", "refresh", "agents install"].each do |again|
      it "still wins after dota #{again}" do
        run_command_and_stop("dota #{again}", fail_on_error: false)
        expect(File.read(skill)).to eq("the team's")
      end
    end

    it "gives way to dota's once the profile drops it" do
      FileUtils.rm_rf(source)
      run_command_and_stop("dota install", fail_on_error: false)
      expect(File.read(skill)).to eq(shipped)
    end
  end

  describe "a skill of the same name whose source failed" do
    let(:repository) { File.join(home, "team") }
    let(:configuration) { "sources:\n  - name: team\n    type: skills\n    repo: file://#{repository}\n" }
    let(:arguments) { "install" }
    let(:setup) do
      FileUtils.mkdir_p(File.join(repository, "skills", "dot-agent"))
      File.write(File.join(repository, "skills", "dot-agent", "SKILL.md"), "the team's")
      [%w[init -q], %w[add .], %w[commit -qm one]].each { HermeticGit.git(repository, *it) }
      run_command_and_stop("dota install")
      work = Dot::Agent::Paths.default(env: {}, home:).work
      clones = Dir.glob("#{work}/**/team", File::FNM_DOTMATCH).select { File.directory?(it) }
      raise "no clone in #{work}" if clones.empty?

      FileUtils.rm_rf([repository, *clones])
    end

    it "is the only copy, and stays", :aggregate_failures do
      expect(command).to have_exit_status(1)
      expect(File.read(skill)).to eq("the team's")
    end
  end

  describe "a team's skill, once the work directory was cleared" do
    let(:configuration) { "sources:\n  - name: own\n    type: skills\n    local: src/skills\n" }
    let(:arguments) { "install --agents-md" }
    let(:setup) do
      source = File.join(home, ".config", "dot-agent", "profile", "src", "skills", "dot-agent")
      FileUtils.mkdir_p(source)
      File.write(File.join(source, "SKILL.md"), "the team's")
      run_command_and_stop("dota install")
      FileUtils.rm_rf(Dot::Agent::Paths.default(env: {}, home:).work)
    end

    it("is saved aside before it is replaced") { expect([File.read(skill), backups.map { File.read(it) }]).to eq([shipped, ["the team's"]]) }
  end

  describe "a copy dota found there, which is behind the gem" do
    let(:arguments) { "install" }
    let(:setup) do
      FileUtils.mkdir_p(copy)
      File.write(skill, "found")
      Dot::Agent::InstallRecord.load(Dot::Agent::Paths.default(env: {}, home:)).tap { it.add(copy, adopted: true) }.save
    end

    it("is saved aside before it is replaced") { expect([File.read(skill), backups.map { File.read(it) }]).to eq([shipped, ["found"]]) }
  end

  describe "agents install, when an installer fails" do
    let(:configuration) do
      "agents:\n  - name: claude\n    exists: \"true\"\n    installer: \"true\"\n  - name: codex\n    exists: \"false\"\n    installer: \"false\"\n"
    end
    let(:arguments) { "agents install" }

    it "gives the skills to the agents that are here, and still fails", :aggregate_failures do
      expect(command).to have_exit_status(1)
      expect(command.stderr).to include("codex failed")
      expect(read_by(".claude")).to eq(shipped)
    end
  end

  describe "agents install, for an agent that has not run yet" do
    let(:agents) { %w[.codex] }
    let(:arguments) { "agents install claude" }

    it("says what to do next") { expect(command.stderr).to include("start it once, then run `dota install`") }
  end

  describe "agents install -n" do
    let(:arguments) { "agents install claude -n" }

    it("writes nothing") { expect([".agents", ".codex/skills"].select { File.exist?(File.join(home, it)) }).to be_empty }
  end

  describe "the record" do
    let(:arguments) { "install" }

    it("names every link, so that `local remove` takes them off") { expect(folders.reject { record.include?("#{it}/skills") }).to be_empty }
  end
end
