# frozen_string_literal: true

require_relative "purging_home"

# What an agent installed goes only through the agent. Every agent here is a
# fake: PATH is a folder of the example's.
RSpec.describe Dot::Agent::Purge::Marketplace do
  include_context "with a purging home"

  let(:configuration) { "agents: [{name: claude}, {name: codex}, {name: grok}, {name: pi}, {name: opencode}, {name: antigravity}]\nsources: []\n" }
  let(:calls) { FakeAgents.calls(bin) }
  let(:claude) { [{ id: "demo@market", scope: "user" }, { id: "team@market", scope: "project" }, { id: "x@builtin", scope: "user" }] }

  # @return [Array<String>] the calls that remove, without the environment
  def removals = calls.grep_v(/ list /).map { it[/\A.*?(?= HOME=)/] }

  before { %w[.claude .codex .grok .pi/agent .config/opencode .gemini].each { FileUtils.mkdir_p(at(it)) } }

  describe "Claude Code" do
    before { FakeAgents.install(bin, "claude", listing: JSON.generate(claude), after: "[]") }

    it "is told to uninstall the user's plugins, and to keep their data" do
      purge
      expect(removals).to eq(["claude plugin uninstall demo@market --scope user --keep-data"])
    end

    it "lists them, and says what stays" do
      purge
      expect(output).to include("demo@market (marketplace plugin, removed by `claude`)", "team@market stays", "uninstalled 1 of 1")
    end

    it "is said not to be in a backup, before the question", :aggregate_failures do
      said = nil
      allow(prompt).to receive(:yes?) { (said ||= output.dup) && false }
      Dot::Agent::Purge.new(paths:, reporter:, prompt:, runner:).call(reset: true, backup: true)
      expect(said).to include("claude: a backup keeps no marketplace plugin, only the command to install it again")
    end

    it "is not believed when listing failed, whatever it printed" do
      File.write(File.join(bin, "claude"), "#!/bin/sh\necho '#{JSON.generate(claude)}'\nexit 1\n")
      purge
      expect(output).to include("its list of plugins could not be understood, so none is touched")
    end

    it "works on the home dota looked at" do
      ENV["CLAUDE_CONFIG_DIR"], saved = "/elsewhere", ENV.fetch("CLAUDE_CONFIG_DIR", nil)
      purge
      expect(calls).to all(include("HOME=#{home} CLAUDE_CONFIG_DIR= "))
    ensure
      ENV["CLAUDE_CONFIG_DIR"] = saved
    end

    it "is told where its folder is when that is not ~/.claude" do
      elsewhere = paths.with(claude: File.join(root, "other"))
      FileUtils.mkdir_p(elsewhere.claude)
      Dot::Agent::Purge.new(paths: elsewhere, reporter:, prompt:, runner:).call(reset: true)
      expect(calls).to all(include("CLAUDE_CONFIG_DIR=#{elsewhere.claude} "))
    end

    it "is not asked to remove anything after a no" do
      allow(prompt).to receive(:yes?).and_return(false)
      purge
      expect(removals).to be_empty
    end

    it "is not asked to remove anything in a dry run" do
      Dot::Agent::Purge.new(paths:, reporter:, prompt: nil, runner:).call(dry_run: true)
      expect(removals).to be_empty
    end

    it "leaves a list for reinstalling in the backup" do
      Dot::Agent::Purge.new(paths:, reporter:, prompt:, runner:).call(reset: true, backup: true)
      expect(File.read(File.join(backup, "RESTORE.txt"))).to include("\nclaude plugin install demo@market --scope user || failed=1\n")
    end

    it "is not asked to remove anything when the backup fails" do
      file(".local/share/dot-agent/purge-backup")
      expect { Dot::Agent::Purge.new(paths:, reporter:, prompt:, runner:).call(reset: true, backup: true) }.to raise_error(Dot::Agent::Error)
      expect(removals).to be_empty
    end
  end

  describe "folders behind a link" do
    let(:configuration) { "agents: [{name: claude}]\nsources: []\n" }

    before {
      FakeAgents.install(bin, "claude", listing: JSON.generate(claude), after: "[]")
      %w[skills plugins].each { FileUtils.mkdir_p(at(".claude/#{it}")) }
      file(".claude/settings.json", "{}")
    }

    # What dota installs: a skill, and a plugin that ~/.claude/plugins gets a link to.
    #
    # @return [void]
    def install
      bundle(".local/share/dot-agent/plugins/dotas")
      install_with_dota("tidy")
    end

    # @param linked [String] moved to the dotfiles, with a link in its place
    # @return [void]
    def move(linked) = FileUtils.mkdir_p(at("dotfiles")) && File.rename(at(linked), at("dotfiles/it")) && link(linked, at("dotfiles/it"))

    %w[.claude .claude/plugins .claude/settings.json].each do |linked|
      { "before dota installed anything" => %i[move install], "after dota installed something" => %i[install move], "with no install" => %i[move] }.each do |time, steps|
        it "leaves the plugins when #{linked} became a link #{time}, and names them" do
          steps.each { it == :move ? move(linked) : install }
          purge
          expect([removals, output]).to match([[], /demo@market stays: removing it would write through the link #{Regexp.escape(at(linked))},/])
        end
      end
    end

    it "removes them when the link is dota's own" do
      FileUtils.rm_rf(at(".claude"))
      bundle(".local/share/dot-agent/plugins/dotas")
      install_with_dota("tidy")
      purge
      expect([File.symlink?(at(".claude/plugins")), removals.size]).to eq([true, 1])
    end

    it "leaves them when the folder became a link while the question waited" do
      allow(prompt).to receive(:yes?) { File.rename(at(".claude"), at("dotfiles")) && File.symlink("dotfiles", at(".claude")).zero? }
      expect([attempt, removals, output]).to match([an_instance_of(Dot::Agent::Purge::Incomplete), [], %r{~/.claude became a link since it was listed}])
    end
  end

  describe "an agent that does not answer" do
    before do
      stub_const("#{described_class}::LIST_SECONDS", 1)
      FakeAgents.install(bin, "claude", listing: "[]")
      File.write(File.join(bin, "claude"), "#!/bin/sh\n/bin/sleep 60\n")
      skill(".claude/skills/mine")
    end

    it "is named and passed over" do
      Dot::Agent::Purge.new(paths:, reporter:, prompt: nil, runner:).call(dry_run: true)
      expect(output).to include("claude: `claude` did not list its plugins within 1 seconds, so none is touched", "~/.claude/skills/mine\n")
    end
  end

  describe "an uninstall that fails, after which the list cannot be read" do
    before { FakeAgents.install(bin, "claude", listing: JSON.generate(claude), after: "not json", remove: "exit 1") }

    it("does not pass for a success") { expect([attempt, output]).to match([have_attributes(message: /demo@market/), /uninstalled 0 of 1/]) }
  end

  describe "an uninstall that fails" do
    before { FakeAgents.install(bin, "claude", listing: JSON.generate(claude), remove: "echo 'not today' >&2; exit 1") }

    it("is reported, with the agent's words, and the exit status is 1") do
      expect(attempt).to have_attributes(message: "not removed: demo@market; the reasons are above", exit_code: 1)
      expect(output).to include("demo@market is still installed: `claude plugin uninstall demo@market --scope user --keep-data` failed: not today")
    end
  end

  describe "a list that cannot be read" do
    ["not json", "{}", "[1]", '[{"scope":"user"}]', "null"].each do |listing|
      it "leaves #{listing} alone" do
        FakeAgents.install(bin, "claude", listing:)
        purge
        expect([removals, output]).to match([[], /claude: its list of plugins could not be understood/])
      end
    end

    it "does not pass on a name that is an option" do
      FakeAgents.install(bin, "claude", listing: JSON.generate([{ id: "--all@market", scope: "user" }]))
      purge
      expect(removals).to be_empty
    end

    it "says when the agent is not installed" do
      purge
      expect(output).to include("claude is not on PATH, so its marketplace plugins were not looked at")
    end

    it "says when the agent cannot be started" do
      FakeAgents.install(bin, "claude", listing: "[]")
      File.write(File.join(bin, "claude"), "#!/no/such/shell\n")
      purge
      expect(output).to include("claude: its plugins could not be listed")
    end
  end

  describe "Codex" do
    let(:installed) do
      { installed: [{ pluginId: "demo@market", installed: true, installPolicy: "AVAILABLE" },
                    { pluginId: "browser@openai", installed: true, installPolicy: "INSTALLED_BY_DEFAULT" }] }
    end

    before { FakeAgents.install(bin, "codex", listing: JSON.generate(installed), after: '{"installed":[]}') }

    it "is told to remove what the user installed, and not Codex's own" do
      purge
      expect(removals).to eq(["codex plugin remove demo@market"])
    end

    it("works on the folder dota looked at") { expect(purge.then { calls }).to all(include("CODEX_HOME=#{at(".codex")}")) }
  end

  describe "Grok" do
    let(:installed) do
      %w[one two].map { { name: it, path: at(".grok/installed-plugins/pack-1"), source: "ada/pack", status: "installed" } } +
        [{ name: "claudes", path: at(".claude/plugins/cache/x"), source: nil }]
    end

    before { FakeAgents.install(bin, "grok", listing: JSON.generate(installed), after: "[]", remove: "test -e #{bin}/once && exit 1; touch() { :> \"$1\"; }; touch #{bin}/once") }

    it "removes its own plugins only, and goes by what is left when one takes another along" do
      expect(attempt).to be_nil
      expect(removals).to eq(["grok plugin uninstall one --confirm --keep-data", "grok plugin uninstall two --confirm --keep-data"])
    end

    it("works on the folder dota looked at") { expect(purge.then { calls }).to all(include("GROK_HOME=#{at(".grok")} ")) }
  end

  describe "Pi" do
    before do
      file(".pi/agent/settings.json", JSON.generate(packages: ["npm:@ada/tools", { source: "../../src/local" }]))
      FakeAgents.install(bin, "pi", listing: "", remove: "echo '{}' > \"$PI_CODING_AGENT_DIR/settings.json\"")
    end

    it "is told to remove each package, a relative one from where it really is" do
      purge
      expect(removals).to eq(["pi remove npm:@ada/tools", "pi remove #{at("src/local")}"])
    end
  end

  describe "Antigravity" do
    it "leaves its plugins to it, and says how to remove them" do
      bundle(".gemini/config/plugins/mine")
      purge
      expect(output).to include("antigravity: its plugins are not looked at, those you added included; `agy plugin` lists and removes them")
      expect(File).to exist(at(".gemini/config/plugins/mine"))
    end
  end

  describe "opencode" do
    it "is left to the person" do
      purge
      expect(output).to include("opencode: packages it installed itself are not looked at; opencode removes them")
    end
  end
end
