# frozen_string_literal: true

RSpec.describe Dot::Agent::AgentHomes do
  subject(:homes) { described_class.new(paths) }

  include_context "with an agents home"

  # @param name [String]
  # @return [Array<String>] the items of one agent, below the home, links marked
  def found(name)
    homes.all.find { it.name == name }.places.flat_map(&:items).map { "#{it.path.delete_prefix("#{home}/")}#{"@" if it.link?}" }
  end

  # @param name [String]
  # @return [Array<String>]
  def strays(name) = homes.named(name).places.flat_map(&:strays).map { it.delete_prefix("#{home}/") }

  it("knows every agent the configuration can name, and two more") { expect(homes.agents.map(&:name)).to eq(%w[claude codex amp opencode grok pi antigravity]) }

  it "knows every agent `configure` offers" do
    expect(YAML.safe_load_file(paths.topics).fetch("agents").keys - homes.agents.map(&:name)).to be_empty
  end

  it("does not make up an agent") { expect(homes.named("cursor")).to be_nil }
  it("finds nothing on a machine without agents") { expect(homes.all.flat_map(&:places).flat_map { it.items + it.strays }).to be_empty }

  it "gives no two places of one agent the same name in a backup" do
    expect(homes.all.map { |found| found.places.map(&:label) }).to all(satisfy { it.uniq == it })
  end

  it "has no place inside a folder an agent keeps for itself" do
    expect(homes.agents.flat_map(&:own) & homes.all.flat_map(&:places).map(&:directory)).to be_empty
  end

  describe "Claude Code" do
    before do
      skill(".claude/skills/mine")
      skill(".claude/skills/Synced/from-the-web")
      skill(".claude/skills/.trash/gone")
      skill(".claude/skills/category/too-deep")
      bundle(".claude/skills/scaffolded")
      file(".claude/skills/manifest.json", "{}")
      bundle(".claude/plugins/handmade")
      file(".claude/plugins/installed_plugins.json", "{}")
      described_class::CLAUDE_PLUGINS.each { bundle(".claude/plugins/#{it}") }
      file(".claude/plugins/unknown/skills/a/SKILL.md")
      link(".claude/skills/broken", "../../nowhere")
    end

    it "finds what people added, and none of Claude's own" do
      expect(found("claude")).to eq(%w[.claude/skills/mine .claude/skills/scaffolded .claude/plugins/handmade])
    end

    it("says what it did not recognise") { expect(strays("claude")).to eq(%w[.claude/skills/broken .claude/skills/category .claude/plugins/unknown]) }

    it "takes a folder in skills/ with only a manifest for a plugin" do
      expect(homes.named("claude").places.first.items.to_h { [it.name, it.kind] }).to eq("mine" => :skills, "scaffolded" => :plugins)
    end
  end

  describe "Antigravity" do
    before do
      %w[config/skills/a antigravity/skills/b antigravity-cli/skills/c skills/d config/skills/pack/1.2.0].each { skill(".gemini/#{it}") }
      bundle(".gemini/config/plugins/p")
    end

    it("finds skills") { expect(found("antigravity")).to eq(%w[.gemini/config/skills/a .gemini/antigravity/skills/b .gemini/antigravity-cli/skills/c .gemini/skills/d]) }
    it("says that it left a folder of versions") { expect(strays("antigravity")).to eq(%w[.gemini/config/skills/pack]) }
    it("leaves its plugins to it") { expect(homes.agents_own?(File.realpath(File.join(home, ".gemini/config/plugins/p")))).to be(true) }
  end

  describe "Grok and Pi moved by their own variables" do
    let(:paths) { super().with(grok: File.join(root, "grok"), pi_agent: File.join(root, "pi")) }

    before { %w[../grok ../pi].each { skill("#{it}/skills/moved") } }

    it("are found there") { expect(%w[grok pi].map { homes.named(it).places.flat_map(&:items).map(&:name) }).to eq([%w[moved], %w[moved]]) }
  end

  describe "folders this user may not read" do
    let(:closed) { FileUtils.mkdir_p(at(".codex/skills/category/closed")).first }

    before do
      skill(".codex/skills/category/deep")
      skill(".agents/skills/pack/fine")
      FileUtils.mkdir_p(at(".agents/skills/pack/closed"))
      link(".codex/skills/pack", "../../.agents/skills/pack")
      File.chmod(0, closed, at(".agents/skills/pack/closed"))
    end

    after { File.chmod(0o700, closed, at(".agents/skills/pack/closed")) }

    it("stop nothing") { expect(found("codex")).to eq(%w[.codex/skills/category/deep .codex/skills/pack@]) }

    it "are named" do
      expect(homes.named("codex").places.flat_map(&:unreadable)).to eq([closed, at(".codex/skills/pack/closed")])
    end
  end

  describe "Codex" do
    before do
      skill(".codex/skills/.system/skill-creator")
      skill(".codex/skills/category/deep")
      bundle(".codex/plugins/anything")
      skill(".agents/skills/tidy")
      link(".codex/skills/tidy", "../../.agents/skills/tidy")
      link(".codex/skills/pack", "../../.agents/skills")
    end

    it("finds skills, and links as links") { expect(found("codex")).to eq(%w[.codex/skills/category/deep .codex/skills/pack@ .codex/skills/tidy@]) }

    it "finds each skill in a folder a link leads to" do
      expect(homes.named("codex").places.first.items.flat_map(&:units).map(&:name)).to eq(%w[category/deep pack/tidy tidy])
    end

    context "with CODEX_HOME" do
      let(:paths) { super().with(codex: File.join(root, "elsewhere")) }

      before { skill("../elsewhere/skills/moved") }

      it("looks there") { expect(homes.named("codex").places.first.items.map(&:name)).to eq(%w[moved]) }
      it("does not call that folder a link") { expect(homes.named("codex").places.first.link_on_the_way).to be_nil }
    end
  end

  describe "the others" do
    before do
      %w[.config/amp/skills/a .config/agents/skills/b .config/opencode/skills/c .config/opencode/skill/d .grok/skills/e .pi/agent/skills/f
         .grok/bundled/skills/no .config/opencode/node_modules/no .pi/agent/git/no .agents/skills/g].each { skill(it) }
      %w[.config/amp/plugins/a.ts .config/opencode/plugins/b.js .config/opencode/plugin/c.ts .pi/agent/extensions/d.ts
         .pi/agent/extensions/pack/index.ts .config/amp/plugins/types.d.ts .pi/agent/extensions/notes.md
         .pi/agent/extensions/other/helper.ts].each { file(it) }
      file(".grok/plugins/loose/hooks/hooks.json", "{}")
      bundle(".grok/plugins/marketplaces")
      bundle(".grok/installed-plugins/demo-1")
      file(".agents/plugins/marketplace.json", "{}")
      bundle(".agents/plugins/h")
    end

    it("finds Amp's") { expect(found("amp")).to eq(%w[.config/amp/skills/a .config/agents/skills/b .config/amp/plugins/a.ts]) }

    it "finds opencode's, in both spellings" do
      expect(found("opencode")).to eq(%w[.config/opencode/skills/c .config/opencode/skill/d .config/opencode/plugins/b.js .config/opencode/plugin/c.ts])
    end

    it("finds Grok's") { expect(found("grok")).to eq(%w[.grok/skills/e .grok/plugins/loose]) }
    it("finds Pi's") { expect(found("pi")).to eq(%w[.pi/agent/skills/f .pi/agent/extensions/d.ts .pi/agent/extensions/pack]) }
    it("finds what every agent shares") { expect(found("shared")).to eq(%w[.agents/skills/g .agents/plugins/h]) }
  end

  it "does not take what `dota hooks` generated for somebody's plugin" do
    [".config/amp/plugins", ".config/opencode/plugins", ".pi/agent/extensions"].each { file("#{it}/dota-hooks.ts") }
    expect(%w[amp opencode pi].flat_map { found(it) }).to be_empty
  end

  it "looks for Amp's in ~/.config whatever XDG_CONFIG_HOME says" do
    skill(".config/amp/skills/a")
    expect(described_class.new(paths.with(config_home: at("xdg"))).named("amp").places.first.items.map(&:name)).to eq(%w[a])
  end

  describe "#agents_own?" do
    before do
      bundle(".claude/plugins/cache/market/demo/1.0.0")
      skill(".claude/skills/mine")
    end

    it { expect(homes).to be_agents_own(at(".claude/plugins/cache/market/demo/1.0.0/skills/x")) }
    it { expect(homes).to be_agents_own(at(".claude/plugins/cache")) }
    it { expect(homes).not_to be_agents_own(at(".claude/skills/mine")) }
    it { expect(homes).not_to be_agents_own(at(".claude/plugins/cached")) }
  end

  describe "links" do
    it "ends at a link that leads back up" do
      skill(".codex/skills/category/one")
      link(".codex/skills/category/up", "..")
      expect(found("codex")).to eq(%w[.codex/skills/category/one])
    end

    it "names the link a place is behind" do
      skill("dotfiles/claude/skills/mine")
      link(".claude", "dotfiles/claude")
      expect(homes.named("claude").places.map(&:link_on_the_way).uniq).to eq([at(".claude")])
    end

    it "names a place that is a link itself" do
      skill("dotfiles/skills/mine")
      link(".codex/skills", "../dotfiles/skills")
      expect(homes.named("codex").places.first.link_on_the_way).to eq(at(".codex/skills"))
    end
  end
end
