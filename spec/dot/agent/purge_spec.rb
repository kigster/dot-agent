# frozen_string_literal: true

require_relative "purge/purging_home"

RSpec.describe Dot::Agent::Purge do
  include_context "with a purging home"

  describe "without --reset-my-environment" do
    let(:options) { { backup: true } }

    before { skill(".claude/skills/mine") }

    it("says why, with the usage status") { expect(attempt).to have_attributes(exit_code: 64, message: /--reset-my-environment is the only way.*dota local gather/) }
    it("changes nothing") { expect { attempt }.not_to(change { snapshot(root) }) }

    it "asks nothing" do
      attempt
      expect(prompt).not_to have_received(:yes?)
    end
  end

  describe "without a terminal" do
    let(:prompt) { nil }

    before { skill(".claude/skills/mine") }

    it("refuses") { expect { expect(attempt).to have_attributes(exit_code: 64, message: /never runs unattended/) }.not_to(change { snapshot(root) }) }
  end

  describe "a home with both kinds" do
    let(:dotas) { people }

    # What must survive any purge: agents' own files, other agents, and things that are no skills.
    let(:others) do
      %w[.claude/skills/synced/web .claude/skills/.trash/old .codex/skills/.system/creator .grok/skills/undeclared
         .claude/plugins/cache/m/p/1/skills/s].map { "#{it}/SKILL.md" } +
        %w[.claude/plugins/installed_plugins.json .claude/settings.json .claude/skills/README.md .claude/skills/notes/todo.txt
           .agents/plugins/marketplace.json .codex/plugins/x/plugin.json .agents/AGENTS.md.mine]
    end

    before do
      %w[skills plugins].each { FileUtils.mkdir_p(at(".claude/#{it}")) }
      install_with_dota("tidy")
      file(".agents/skills/tidy/SKILL.md", "edited\n") # dota's still, edited or not
      dotas
      skill(".agents/skills/shared")
      skill(".claude/skills/mine")
      file(".claude/skills/mine/deep/er/x", "x")
      skill(".codex/skills/category/deep")
      link(".codex/skills/tidy", "../../.agents/skills/tidy")
      bundle(".agents/plugins/tools")
      others.each { file(it, "{}") }
    end

    it "removes what dota did not install, and nothing else" do
      purge
      expect(people.keys).to match_array((dotas.keys + others).uniq)
    end

    it "leaves an edited skill of dota's as it is" do
      purge
      expect(File.read(at(".agents/skills/tidy/SKILL.md"))).to eq("edited\n")
    end

    it "lists every item before it asks" do
      purge
      expect(output).to include("~/.claude/skills/mine\n", "~/.codex/skills/category/deep\n", "~/.codex/skills/tidy -> ../../.agents/skills/tidy (only the link)",
                                "~/.agents/skills/shared\n", "~/.agents/plugins/tools\n", "~/.claude/skills/notes stays: not a skill")
    end

    it "asks once for each agent, and Enter means no" do
      purge
      expect(prompt).to have_received(:yes?).with(%r{\ADelete for good, with no backup, what is listed \(\d\) from (claude|codex|~/.agents)}, default: false).exactly(3).times
    end

    it "says in the question that a copy is kept, when one is" do
      described_class.new(paths:, reporter:, prompt:, runner:).call(reset: true, backup: true)
      expect(prompt).to have_received(:yes?).with(/\AMove to a backup what is listed/, default: false).exactly(3).times
    end

    context "when somebody says no" do
      let(:prompt) { agreeing(false) }

      it("changes nothing") { expect { purge }.not_to(change { snapshot(root) }) }
    end

    context "when a real prompt has its input closed" do
      let(:prompt) { Dot::Agent::TerminalPrompt.new(input: File.open(File::NULL), output: StringIO.new) }

      it("changes nothing") { expect { attempt }.not_to(change { snapshot(root) }) }
    end

    context "when only one agent gets a yes" do
      let(:prompt) { agreeing(false, true, false) }

      it "touches that one only" do
        before = people.keys
        purge
        expect(before - people.keys).to eq(%w[.codex/skills/category/deep/SKILL.md .codex/skills/tidy])
      end
    end

    [TTY::Reader::InputInterrupt, EOFError].each do |error|
      context "when the last question ends in #{error}" do
        let(:prompt) do
          answers = [true, true]
          instance_double(TTY::Prompt).tap { |double| allow(double).to receive(:yes?) { answers.shift || raise(error) } }
        end

        it("has deleted nothing") { expect { expect(attempt).to be_a(Interrupt) }.not_to(change { snapshot(root) }) }
      end
    end

    context "with a dry run, neither flag nor terminal" do
      let(:options) { { dry_run: true } }
      let(:prompt) { nil }

      it("changes nothing") { expect { purge }.not_to(change { snapshot(root) }) }

      it "lists the same" do
        purge
        expect(output).to include("~/.claude/skills/mine", "dry run: nothing was removed", "without it, it is gone for good")
      end
    end

    context "with a dry run and the flag" do
      let(:options) { { dry_run: true, reset: true, backup: true } }

      it("changes nothing") { expect { purge }.not_to(change { snapshot(root) }) }
    end
  end

  # Found by an install, identical to its source: recorded, but not dota's.
  describe "a skill dota recorded and did not write" do
    let(:options) { { reset: true, backup: true } }
    let(:mine) { at(".agents/skills/mine/SKILL.md") }

    before do
      file(".agents/skills/mine/SKILL.md", "---\nname: mine\n---\n\ndota's\n")
      install_with_dota("mine", "enigma")
    end

    it("is in the record") { expect(Dot::Agent::InstallRecord.load(paths)).to be_adopted(at(".agents/skills/mine")) }

    context "when somebody says no" do
      let(:prompt) { agreeing(false) }

      it("is listed, asked about and left", :aggregate_failures) do
        expect { purge }.not_to(change { snapshot(root) })
        expect(output).to include("~/.agents/skills/mine")
        expect(output).not_to include("~/.agents/skills/enigma")
      end
    end

    context "when somebody says yes" do
      it "is in the backup, and what dota wrote stays", :aggregate_failures do
        body = File.read(mine)
        purge
        expect(File).not_to exist(mine)
        expect(File).to exist(at(".agents/skills/enigma/SKILL.md"))
        expect(Dir.glob("#{backup}/**/mine/SKILL.md", File::FNM_DOTMATCH).map { File.read(it) }).to eq([body])
      end
    end
  end

  describe "when dota linked ~/.claude/skills and plugins as a whole" do
    before do
      bundle(".local/share/dot-agent/plugins/dotas")
      install_with_dota("tidy")
      skill(".claude/skills/mine")
      skill(".claude/skills/synced/web")
      Dot::Agent::AgentHomes::CLAUDE_PLUGINS.each { bundle(".claude/plugins/#{it}") }
    end

    it "removes the skill from ~/.agents, once, and leaves Claude's own" do
      gone = snapshot.keys
      purge
      expect(gone - snapshot.keys).to eq(%w[.agents/skills/mine/SKILL.md])
    end
  end

  describe "before the first install" do
    before { skill(".claude/skills/mine") }

    it "works, and says that nothing is recorded" do
      purge
      expect([people, output]).to match([{}, /no record of installing anything here/])
    end

    it "does nothing the second time" do
      purge
      described_class.new(paths:, reporter:, prompt: agreeing(false), runner:).call(**options)
      expect(output.scan("nothing was removed").size).to eq(1)
    end
  end

  describe "links" do
    before { skill("src/mine") }

    it "removes a link and never what it leads to" do
      link(".claude/skills/mine", "../../src/mine")
      purge
      expect(people.keys).to eq(%w[src/mine/SKILL.md])
    end

    it "removes a link to the home directory itself, and only the link" do
      file("SKILL.md", "---\nname: home\n---\n")
      link(".codex/skills/home", "../..")
      purge
      expect(people.keys).to eq(%w[SKILL.md src/mine/SKILL.md])
    end

    it "removes a link inside a skill as a link" do
      skill(".claude/skills/own")
      link(".claude/skills/own/ref", "../../../src")
      purge
      expect(people.keys).to eq(%w[src/mine/SKILL.md])
    end

    %w[.claude .claude/skills].each do |folder|
      it "does not reach through #{folder}, linked before dota installed anything, and says so" do
        skill("dotfiles/#{folder}/#{"skills/" if folder == ".claude"}kept")
        link(folder, folder == ".claude" ? "dotfiles/.claude" : "../dotfiles/.claude/skills")
        install_with_dota("tidy")
        expect { purge }.not_to(change { people })
        expect(output).to include("~/.claude/skills stays: reached through the link #{at(folder)}")
      end

      it "does not reach through #{folder}, moved to the dotfiles afterwards, and says so" do
        skill(".claude/skills/kept")
        install_with_dota("tidy")
        FileUtils.mkdir_p(at("dotfiles")) && File.rename(at(folder), at("dotfiles/it")) && link(folder, at("dotfiles/it"))
        expect { purge }.not_to(change { people })
        expect(output).to include("~/.claude/skills stays: reached through the link #{at(folder)}")
      end
    end

    it "leaves a link that leads nowhere" do
      link(".claude/skills/gone", "../../nowhere")
      expect { purge }.not_to(change { people })
    end
  end

  describe "what it refuses to delete" do
    it "is a skill that holds dota's own folders" do
      skill(".codex/skills/all")
      nested = paths.with(work: at(".codex/skills/all/work"))
      file(".codex/skills/all/work/x")
      described_class.new(paths: nested, reporter:, prompt:, runner:).call(reset: true)
      expect(File).to exist(at(".codex/skills/all/SKILL.md"))
    end

    it "is anything, when the record is damaged" do
      skill(".claude/skills/mine")
      file(".agents/.dot-agent-installed.csv", "nonsense\n")
      expect { expect(attempt).to be_a(Dot::Agent::ConfigError) }.not_to(change { snapshot })
    end

    it "is anything, when the configuration is invalid" do
      skill(".claude/skills/mine")
      File.write(paths.config_file, "sources: nope\n")
      expect { expect(attempt).to be_a(Dot::Agent::ConfigError) }.not_to(change { snapshot })
    end

    it "is something that changed while the question waited" do
      skill(".claude/skills/mine")
      allow(prompt).to receive(:yes?) { file(".claude/skills/mine/new", "work") && true }
      expect([attempt, File.exist?(at(".claude/skills/mine/new"))]).to match([an_instance_of(described_class::Incomplete), true])
    end

    it "is something dota recorded as its own while the question waited" do
      skill(".agents/skills/tidy")
      mine = instance_double(Dot::Agent::InstallRecord, wrote?: false, rows: [])
      dotas = instance_double(Dot::Agent::InstallRecord, wrote?: true, rows: [])
      allow(Dot::Agent::InstallRecord).to receive(:load).with(paths).and_return(mine, dotas)
      expect([attempt, File.exist?(at(".agents/skills/tidy/SKILL.md"))]).to match([an_instance_of(described_class::Incomplete), true])
    end

    it "is anything in a folder that became a link while the question waited" do
      skill(".claude/skills/mine")
      moved = -> { File.rename(at(".claude"), at("dotfiles")) && File.symlink("dotfiles", at(".claude")) }
      allow(prompt).to receive(:yes?) { File.exist?(at("dotfiles")) || moved.call.zero? }
      attempt
      expect(File).to exist(at("dotfiles/skills/mine/SKILL.md"))
    end

    it "is anything in a category folder that became a link while the question waited" do
      skill(".codex/skills/category/deep")
      moved = -> { FileUtils.mkdir_p(at("dotfiles")) && File.rename(at(".codex/skills/category"), at("dotfiles/category")) && link(".codex/skills/category", at("dotfiles/category")) }
      allow(prompt).to receive(:yes?) { File.exist?(at("dotfiles")) || moved.call.is_a?(String) }
      expect(attempt).to be_a(described_class::Incomplete)
      expect(File).to exist(at("dotfiles/category/deep/SKILL.md"))
    end

    it "is what an agent keeps for itself, whichever agent's folder it is reached from" do
      skill(".grok/bundled/skills/theirs")
      described_class.new(paths: paths.with(codex: at(".grok/bundled")), reporter:, prompt:, runner:).call(reset: true)
      expect([File.exist?(at(".grok/bundled/skills/theirs/SKILL.md")), output]).to match([true, /an agent keeps it for itself/])
    end
  end

  describe "a folder that cannot be deleted" do
    before do
      skill(".claude/skills/a")
      skill(".claude/skills/stuck")
      file(".claude/skills/stuck/in/x")
      File.chmod(0o555, at(".claude/skills/stuck/in"))
    end

    after { File.chmod(0o755, at(".claude/skills/stuck/in")) if File.exist?(at(".claude/skills/stuck/in")) }

    it "is reported, the rest goes, and the next purge finds it again" do
      skip "root can delete anything" if Process.uid.zero?
      expect(attempt).to have_attributes(message: %r{not removed: ~/.claude/skills/stuck}, exit_code: 1)
      expect(people.keys).to eq(%w[.claude/skills/stuck/SKILL.md .claude/skills/stuck/in/x])
    end
  end

  describe "what this user may not read" do
    before do
      skill(".claude/skills/fine")
      skill(".claude/skills/half")
      File.chmod(0, file(".claude/skills/half/notes.md"), FileUtils.mkdir_p(at(".codex/skills/closed")).first)
    end

    after { File.chmod(0o700, at(".claude/skills/half/notes.md"), at(".codex/skills/closed")) }

    it "stays, and stops nothing else" do
      expect(attempt).to have_attributes(message: %r{~/.*half.*~/.codex/skills/closed}, exit_code: 1)
      expect(%w[fine half].map { File.exist?(at(".claude/skills/#{it}")) }).to eq([false, true])
    end
  end

  it "prints no control characters from a name" do
    link(".claude/skills/bad\e[2J", skill("src/mine"))
    purge
    expect(output).to include('bad\e[2J').and(satisfy { !it.include?("\e[2J") })
  end

  describe "an interrupted deletion" do
    let(:configuration) { "agents: [{name: claude}, {name: pi}]\nsources: []\n" }
    let(:clock) { { left: nil } }

    # @return [void]
    def arrange
      %w[skills/mine/SKILL.md skills/mine/a.md skills/mine/agents/openai.yaml skills/mine/package.json skills/mine/plugin.json skills/mine/zz/b.md
         plugins/with/.claude-plugin/a.json plugins/with/.claude-plugin/plugin.json plugins/with/.claude-plugin/z.json plugins/with/aa plugins/with/skills/x/SKILL.md
         plugins/without/hooks/a.sh plugins/without/hooks/hooks.json plugins/without/hooks/z.sh plugins/without/aa plugins/without/zz
         plugins/parts/skills/x/SKILL.md plugins/parts/package.json].each { file(".agents/#{it}") }
      %w[SKILL.md index.ts package.json plugin.json lib/x.ts a.md m.md y.md zz/z.md README.md].each { file(".pi/agent/extensions/pack/#{it}") }
      %w[SKILL.md commands/a.md .mcp.json].each { file(".claude/skills/other/#{it}") }
    end

    # @return [Array<String>] folders that still hold a file, and that no purge would find again
    def lost
      folders = Dir.glob(%w[.agents/skills/* .agents/plugins/* .pi/agent/extensions/* .claude/skills/*].map { at(it) })
      folders.select { snapshot(it).any? } - Dot::Agent::AgentHomes.new(paths).all.flat_map(&:places).flat_map(&:items).map(&:path)
    end

    # @param steps [Integer] how many files and folders go before the interruption
    # @return [Boolean] whether there was one
    def interrupted_after?(steps)
      arrange
      clock[:left] = steps
      described_class.new(paths:, reporter:, prompt:, runner:).call(reset: true)
      false
    rescue Interrupt
      true
    ensure
      clock[:left] = nil
    end

    before do
      [[File, :unlink], [Dir, :rmdir]].each do |owner, name|
        allow(owner).to receive(name).and_wrap_original do |remove, *paths|
          clock[:left] && (clock[:left] -= 1).negative? ? raise(Interrupt) : remove.call(*paths)
        end
      end
    end

    it "is found again by the next purge, wherever it was interrupted" do
      steps = (0..).lazy.take_while { interrupted_after?(it) }.map { [it, lost] }.to_a
      expect(steps.reject { it.last.empty? }).to be_empty
      expect(steps.size).to be > 30
    end
  end

  describe "a plugin whose hooks are a link" do
    it "loses the link, and not what it leads to" do
      file("dotfiles/hooks/hooks.json", "{}")
      file("dotfiles/hooks/run.sh")
      link(".agents/plugins/tools/hooks", at("dotfiles/hooks"))
      purge
      expect(people.keys).to eq(%w[dotfiles/hooks/hooks.json dotfiles/hooks/run.sh])
    end
  end

  it "removes a skill whose file is called skill.md, where the disk ignores case" do
    skill(".claude/skills/mine")
    File.rename(at(".claude/skills/mine/SKILL.md"), at(".claude/skills/mine/skill.md"))
    skip "this disk minds the case" unless File.exist?(at(".claude/skills/mine/SKILL.md"))
    expect([attempt, people]).to eq([nil, {}])
  end

  describe "agents" do
    let(:configuration) { "agents:\n  - name: cursor\n  - name: pi\nsources: []\n" }

    before do
      skill(".claude/skills/mine")
      file(".pi/agent/extensions/one.ts")
      file(".pi/agent/extensions/dota-hooks.ts")
    end

    it "looks only at those the configuration names" do
      purge
      expect(people.keys).to eq(%w[.claude/skills/mine/SKILL.md .pi/agent/extensions/dota-hooks.ts])
    end

    it "names those it does not know" do
      purge
      expect(output).to include("cursor: dota does not know where it keeps skills")
    end

    context "when there are none" do
      let(:configuration) { "sources: []\n" }

      it "touches nothing, ~/.agents included" do
        skill(".agents/skills/shared")
        expect { purge }.not_to(change { people })
      end
    end
  end
end
