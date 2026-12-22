# frozen_string_literal: true

RSpec.describe Dot::Agent::Hooks do
  include_context "with a hooks profile"

  let(:mine) { { "type" => "command", "command" => "mine" } }
  let(:theirs) { { "model" => "m", "env" => { "TOKEN" => "a//b" }, "hooks" => { "PreToolUse" => [{ "matcher" => "Bash", "hooks" => [mine] }] } } }
  let(:guard_group) { { "matcher" => "Bash", "hooks" => [guard] } }

  describe "installing where there is no settings file" do
    before { install }

    it { expect(json(settings)).to eq("hooks" => { "PreToolUse" => [guard_group] }) }
    it { expect(File.stat(settings).mode & 0o777).to eq(0o600) }
    it { expect(File.stat(record).mode & 0o777).to eq(0o600) }
    it { expect(err.string).to include("claude: PreToolUse(Bash) guard added to ~/.claude/settings.json") }
    it { expect(hooks.installed).to eq(["~/.claude/settings.json: PreToolUse(Bash) guard"]) }
    it { expect { install }.not_to(change { File.stat(settings).mtime }) }

    it("keeps its record on the machine") { expect(record).to eq(File.join(home, ".local", "share", "dot-agent", "hooks.json")) }
    it("writes nothing into the profile") { expect(Dir.glob("**/*", File::FNM_DOTMATCH, base: paths.profile) - ["."]).to be_empty }

    it "takes the file away again, since nothing else is in it" do
      hooks.remove
      expect(File.exist?(settings)).to be(false)
      expect(hooks.installed).to be_empty
    end

    it "keeps the file once something else is in it" do
      write(settings, JSON.generate(json(settings).merge("model" => "m")))
      hooks.remove
      expect(json(settings)).to eq("model" => "m")
    end
  end

  describe "installing beside what is there" do
    before do
      write(settings, JSON.generate(theirs), 0o640)
      install
    end

    let(:backup) { Dir.glob("#{settings}.backup.on.*") }

    it { expect(json(settings)).to eq(theirs.merge("hooks" => { "PreToolUse" => [*theirs["hooks"]["PreToolUse"], guard_group] })) }
    it { expect(backup.map { File.read(it) }).to eq([JSON.generate(theirs)]) }
    it { expect((backup + [settings]).map { File.stat(it).mode & 0o777 }).to all(eq(0o640)) }

    it "gives the file back as it was" do
      hooks.remove
      expect(json(settings)).to eq(theirs)
    end

    it "removes nothing in a dry run, and says what it would" do
      expect { hooks.remove(dry_run: true) }.not_to(change { [File.read(settings), File.read(record)] })
      expect(err.string).to include("dry run: nothing written", "guard removed from")
    end

    it "replaces a hook whose configuration changed" do
      install(configuration: configured(section: { "PreToolUse" => [{ "matcher" => "Bash", "hooks" => [guard.merge("timeout" => 5)] }] }))
      expect(json(settings)["hooks"]["PreToolUse"]).to eq([*theirs["hooks"]["PreToolUse"], guard_group.merge("hooks" => [guard.merge("timeout" => 5)])])
    end

    it "takes back a hook the configuration dropped" do
      install(configuration: configured(section: {}))
      expect(json(settings)).to eq(theirs)
      expect(err.string).to include("the configuration has no hooks")
    end

    it "takes back the hooks of an agent the configuration dropped" do
      install(configuration: configured(agents: ["cursor"]))
      expect(json(settings)).to eq(theirs)
    end
  end

  describe "an identical hook that was already there" do
    before do
      write(settings, JSON.generate("hooks" => { "PreToolUse" => [guard_group] }))
      install
    end

    it { expect(json(settings)["hooks"]["PreToolUse"]).to eq([guard_group]) }
    it { expect(err.string).to include("was already there; dota leaves it to you") }
    it { expect(File.exist?(record)).to be(false) }
    it { expect { hooks.remove }.not_to(change { File.read(settings) }) }
  end

  describe "a hook edited since dota added it" do
    let(:edited) { { "hooks" => { "PreToolUse" => [guard_group.merge("hooks" => [guard.merge("timeout" => 9)])] } } }

    before do
      install
      write(settings, JSON.generate(edited))
    end

    it("is not what a removal takes") { expect([hooks.installed, hooks.edited]).to eq([[], ["~/.claude/settings.json: PreToolUse(Bash) guard"]]) }

    it "is not added a second time" do
      install
      expect(json(settings)).to eq(edited)
      expect(err.string).to include("was edited in ~/.claude/settings.json since dota added it; left as it is")
    end

    it "is not removed" do
      hooks.remove
      expect(json(settings)).to eq(edited)
      expect(err.string).to include("it stays, and is yours now")
    end

    it "is not joined by a second one when the configuration changes, now or on a later run" do
      2.times { install(configuration: configured(section: { "PreToolUse" => [guard_group.merge("hooks" => [guard.merge("timeout" => 3)])] })) }
      expect([json(settings), err.string.include?("yours now")]).to eq([edited, false])
      expect(err.string).to include("left as it is, without what the configuration has since changed")
    end

    it "is not removed when the configuration drops it" do
      install(configuration: configured(section: {}))
      expect(json(settings)).to eq(edited)
      expect(err.string).to include("it stays, and is yours now")
    end
  end

  describe "one script on two matchers, one of them edited" do
    let(:other) { guard_group.merge("matcher" => "Write") }
    let(:both) { configured(section: { "PreToolUse" => [guard_group, other] }) }
    let(:edited) { other.merge("hooks" => [guard.merge("timeout" => 9)]) }

    before { install(configuration: both) }

    it "gets the other back when that was deleted" do
      write(settings, JSON.generate("hooks" => { "PreToolUse" => [edited] }))
      install(configuration: both)
      expect(json(settings)["hooks"]["PreToolUse"]).to eq([edited, guard_group])
    end

    it "keeps the edited one alone in place of its successor" do
      write(settings, JSON.generate("hooks" => { "PreToolUse" => [guard_group, edited] }))
      install(configuration: configured(section: { "PreToolUse" => [guard_group, guard_group.merge("matcher" => "Edit")] }))
      expect(json(settings)["hooks"]["PreToolUse"]).to eq([guard_group, edited])
    end
  end

  describe "a file with a number JSON cannot express" do
    before { write(settings, %({"big": 1e999})) }

    it "stops before anything is written or recorded" do
      expect { install }.to raise_error(Dot::Agent::ConfigError, /holds a number JSON cannot express/)
      expect([File.read(settings), File.exist?(record)]).to eq([%({"big": 1e999}), false])
    end
  end

  describe "a hook its user deleted" do
    before do
      install
      write(settings, "{}")
    end

    it "comes back on the next install" do
      install
      expect(json(settings)["hooks"]["PreToolUse"]).to eq([guard_group])
    end

    it "leaves nothing to remove" do
      hooks.remove
      expect(json(settings)).to eq({})
      expect(hooks.installed).to be_empty
    end
  end

  describe "a group its user gave another hook and another key" do
    let(:shared) { guard_group.merge("hooks" => [mine, guard], "note" => "x") }

    before { install }

    it "loses only dota's hook" do
      write(settings, JSON.generate("hooks" => { "PreToolUse" => [shared] }))
      hooks.remove
      expect(json(settings)["hooks"]["PreToolUse"]).to eq([shared.merge("hooks" => [mine])])
    end

    it "stays when only dota's hook was in it, for the key dota does not know" do
      write(settings, JSON.generate("hooks" => { "PreToolUse" => [guard_group.merge("note" => "x")] }))
      hooks.remove
      expect(json(settings)["hooks"]["PreToolUse"]).to eq([{ "matcher" => "Bash", "hooks" => [], "note" => "x" }])
    end
  end

  describe "a file that cannot be merged into" do
    let(:agents) { %w[codex claude] }

    {
      "JSON cut short" => ['{"a": ', /not valid JSON/],
      "a list" => ["[]", /shape dota does not know/],
      "a comment" => ["{} // mine", /has comments/],
      "a key given twice" => ['{"a": 1, "a": 2}', /not valid JSON/],
      "bytes that are not UTF-8" => ["{\"a\": \"\xFF\"}", /not valid JSON/],
      "hooks that are a list" => ['{"hooks": []}', /shape dota does not know/],
      "an event that is a mapping" => ['{"hooks": {"Stop": {}}}', /shape dota does not know/],
      "a group that is a string" => ['{"hooks": {"Stop": ["x"]}}', /shape dota does not know/]
    }.each do |label, (body, message)|
      it "stops at #{label} before writing anything" do
        write(settings, body)
        expect { install }.to raise_error(Dot::Agent::ConfigError, message)
        expect([File.binread(settings), File.exist?(codex_file), File.exist?(record)]).to eq([body.b, false, false])
      end
    end

    it "stops at a link, and leaves its target alone" do
      write(File.join(home, "elsewhere.json"), "{}")
      FileUtils.mkdir_p(File.dirname(settings))
      File.symlink(File.join(home, "elsewhere.json"), settings)
      expect { install }.to raise_error(Dot::Agent::ConfigError, /symbolic link/)
      expect(File.read(File.join(home, "elsewhere.json"))).to eq("{}")
    end

    it "stops at a directory" do
      FileUtils.mkdir_p(settings)
      expect { install }.to raise_error(Dot::Agent::ConfigError, /is not a file/)
    end
  end

  describe "a file the agent writes while dota works" do
    before do
      write(settings, JSON.generate(theirs))
      allow(Dot::Agent::BackupName).to receive(:free).and_wrap_original do |free, *args|
        File.write(settings, '{"model": "new"}')
        free.call(*args)
      end
    end

    it "is left as the agent wrote it" do
      expect { install }.to raise_error(Dot::Agent::Error, /changed while dota was working/)
      expect(File.read(settings)).to eq('{"model": "new"}')
    end
  end

  describe "a run that stops between the record and the file" do
    before do
      allow(File).to receive(:rename).and_call_original
      allow(File).to receive(:rename).with(anything, settings).and_raise(Interrupt)
      expect { install }.to raise_error(Interrupt) # rubocop:disable RSpec/ExpectInHook
      allow(File).to receive(:rename).and_call_original
    end

    it "is finished by the next one" do
      install
      expect(json(settings)["hooks"]["PreToolUse"]).to eq([guard_group])
      hooks.remove
      expect(File.exist?(settings)).to be(false)
    end

    it "can be taken back" do
      hooks.remove
      expect(hooks.installed).to be_empty
    end
  end

  describe "a dry run" do
    let(:agents) { %w[claude pi] }

    before { install(typescript: true, dry_run: true) }

    it { expect([settings, pi_file, record].select { File.exist?(it) }).to be_empty }
    it { expect(err.string).to include("dry run: nothing written", "added to ~/.claude/settings.json", "generated ~/.pi/agent/extensions/dota-hooks.ts") }
  end

  describe "scripts of the profile" do
    let(:scripts) { { "my guard.sh" => "#!/bin/sh\ntouch #{home}/ran\n" } }
    let(:guard) { { "type" => "command", "script" => "src/hooks/my guard.sh", "args" => ["a b"], "timeout" => 3 } }

    it "become absolute, quoted commands, and are never run" do
      install
      command = json(settings).dig("hooks", "PreToolUse", 0, "hooks", 0)
      expect(command).to eq("type" => "command", "command" => "#{paths.profile}/src/hooks/my\\ guard.sh a\\ b", "timeout" => 3)
      expect(File.exist?(File.join(home, "ran"))).to be(false)
    end

    it "must be executable" do
      File.chmod(0o644, File.join(paths.profile, "src", "hooks", "my guard.sh"))
      expect { install }.to raise_error(Dot::Agent::ConfigError, /my guard\.sh is not executable; run chmod \+x/)
      expect(File.exist?(settings)).to be(false)
    end

    it "must exist" do
      File.delete(File.join(paths.profile, "src", "hooks", "my guard.sh"))
      expect { install }.to raise_error(Dot::Agent::ConfigError, %r{there is no src/hooks/my guard\.sh})
    end

    it "must not be links" do
      File.symlink("/bin/sh", File.join(paths.profile, "src", "hooks", "link"))
      section = { "Stop" => [{ "hooks" => [{ "type" => "command", "script" => "src/hooks/link" }] }] }
      expect { install(configuration: configured(section:)) }.to raise_error(Dot::Agent::ConfigError, /symbolic link/)
    end
  end

  describe "choosing agents" do
    let(:agents) { %w[claude codex cursor pi] }

    it "does only the ones named" do
      install("codex")
      expect(File.exist?(codex_file)).to be(true)
      expect(File.exist?(settings)).to be(false)
    end

    it "refuses one the configuration does not list" do
      expect { install("amp") }.to raise_error(Dot::Agent::ConfigError, /not listed under agents: amp/)
    end

    it "names the ones it cannot do, and the flag for the ones that run plugins" do
      install
      expect(err.string).to include("cursor: dota knows no way", "pi: it runs plugins, not hooks; --typescript generates one")
      expect(err.string).to include("codex: it runs a new or changed hook only after you trust it; open /hooks in Codex")
    end

    it "says when there is none" do
      install(configuration: configured(agents: []))
      expect(err.string).to include("the configuration lists no agents")
    end
  end

  describe "Grok" do
    let(:agents) { %w[claude grok] }

    it "reads Claude Code's hooks when it is a target too" do
      install
      expect(File.exist?(grok_file)).to be(false)
      expect(err.string).to include("grok: it reads the hooks in Claude Code's settings.json by itself")
    end

    it "gets its own without Claude Code, until Claude Code has them" do
      install(configuration: configured(agents: ["grok"]))
      expect(json(grok_file)["hooks"]).to eq("PreToolUse" => [guard_group])
      install
      expect(File.exist?(grok_file)).to be(false)
    end

    it "counts the hooks Claude Code already has" do
      install("claude")
      install("grok")
      expect(File.exist?(grok_file)).to be(false)
    end

    it "gets the ones Claude Code's file does not have yet" do
      install("claude")
      install("grok", configuration: configured(section: section.merge("Stop" => [{ "hooks" => [guard] }])))
      expect(json(grok_file)["hooks"].keys).to eq(["Stop"])
    end

    it "gets the ones its user deleted from Claude Code's file" do
      install("claude")
      write(settings, "{}")
      install("grok")
      expect(json(grok_file)["hooks"]).to eq("PreToolUse" => [guard_group])
    end

    it "needs none that its user edited in Claude Code's file" do
      install("claude")
      write(settings, JSON.generate("hooks" => { "PreToolUse" => [guard_group.merge("hooks" => [guard.merge("timeout" => 9)])] }))
      install("grok")
      expect(File.exist?(grok_file)).to be(false)
    end

    it "gets its own when Claude Code's file cannot be read" do
      write(settings, "{ // mine\n}")
      install("grok")
      expect(json(grok_file)["hooks"]).to eq("PreToolUse" => [guard_group])
    end

    it "gets the ones Claude Code cannot run" do
      install(configuration: configured(section: section.merge("SessionStart" => [{ "hooks" => [{ "type" => "http", "url" => "https://example.com" }] }])))
      expect(json(grok_file)["hooks"].keys).to eq(["SessionStart"])
    end

    it "names a guard it will skip in Claude Code's file" do
      install(configuration: configured(section: { "PreToolUse" => [guard_group.merge("hooks" => [guard.merge("if" => "Bash(git *)")])] }))
      expect(err.string).to include("grok: PreToolUse(Bash) guard: skipped by Grok, it has no if:")
    end

    it "gets its own when Claude Code's directory is not the one Grok reads" do
      moved = Dot::Agent::Paths.default(env: { "CLAUDE_DIR" => File.join(home, "elsewhere") }, home:)
      FileUtils.mkdir_p(paths.profile)
      described_class.new(paths: moved, reporter:).install(configured, [])
      expect(json(grok_file)["hooks"].keys).to eq(["PreToolUse"])
    end

    it("says that a folder must be trusted") { expect { install }.to change(err, :string).to(include("/hooks-trust")) }
  end

  describe "Antigravity" do
    it "is told apart, since a guard would block nothing there" do
      install(configuration: configured(agents: %w[antigravity]))
      expect(err.string).to include("antigravity: its hooks have a protocol of their own, in which exit code 2 blocks nothing")
    end
  end

  describe "the plugin for Amp" do
    let(:agents) { %w[amp] }

    it "says what a PreToolUse hook changes there" do
      install(typescript: true)
      expect(err.string).to include("a call no hook blocks is answered `allow`")
    end

    it "says nothing of it without one" do
      install(configuration: configured(section: { "Stop" => [{ "hooks" => [guard] }] }), typescript: true)
      expect(err.string).not_to include("allow")
    end
  end

  describe "a generated plugin" do
    let(:agents) { %w[pi] }

    before { install(typescript: true) }

    it { expect(File.read(pi_file)).to start_with("// Generated by `dota hooks --typescript`") }
    it { expect(hooks.installed).to eq(["~/.pi/agent/extensions/dota-hooks.ts"]) }
    it { expect { install(typescript: true) }.not_to(change { File.stat(pi_file).mtime }) }

    it "stays when a later run does not ask for plugins" do
      install
      expect(File.exist?(pi_file)).to be(true)
      expect(err.string).to include("the plugin generated earlier stays as it is")
    end

    it "is written again when the hooks change" do
      install(configuration: configured(section: { "Stop" => [{ "hooks" => [mine] }] }), typescript: true)
      expect(File.read(pi_file)).to include('"command": "mine"')
      expect(err.string).to include("pi: updated ~/.pi/agent/extensions/dota-hooks.ts")
    end

    it "goes when no hook is left for it" do
      install(configuration: configured(section: { "Notification" => [{ "hooks" => [mine] }] }), typescript: true)
      expect(File.exist?(pi_file)).to be(false)
      expect(err.string).to include("pi: Notification mine: left out, it has no Notification event")
    end

    it "goes with everything else dota added" do
      hooks.remove
      expect(File.exist?(pi_file)).to be(false)
      expect(json(record)["files"]).to be_empty
    end

    describe "when it was edited" do
      let(:changed) { configured(section: { "Stop" => [{ "hooks" => [mine] }] }) }

      before { File.write(pi_file, "// mine\n", mode: "a") }

      it("is not replaced") { expect { install(configuration: changed, typescript: true) }.not_to(change { File.read(pi_file) }) }
      it("is not removed") { expect { hooks.remove }.not_to(change { File.read(pi_file) }) }

      it { expect([hooks.installed, hooks.edited]).to eq([[], ["~/.pi/agent/extensions/dota-hooks.ts"]]) }

      it "is still known to be edited on the run after" do
        2.times { install(configuration: changed, typescript: true) }
        expect(err.string.scan("was edited since dota generated it").size).to eq(2)
      end
    end

    it "is not removed when a link took its place" do
      File.rename(pi_file, "#{pi_file}.moved")
      File.symlink("#{pi_file}.moved", pi_file)
      expect { hooks.remove }.to raise_error(Dot::Agent::ConfigError, /symbolic link/)
      expect(File.exist?("#{pi_file}.moved")).to be(true)
    end
  end

  describe "a file under the plugin's name that dota did not write" do
    let(:agents) { %w[pi] }

    before { write(pi_file, "// mine\n") }

    it "is never replaced or removed" do
      install(typescript: true)
      hooks.remove
      expect(File.read(pi_file)).to eq("// mine\n")
      expect(err.string).to include("is there and dota did not write it; left as it is, move it aside to get dota's")
    end
  end

  describe "a record that is not dota's" do
    let(:claim) { { "agent" => "claude", "created" => true, "entries" => [{ "event" => "Stop", "matcher" => nil, "handler" => mine }] } }
    let(:victim) { File.join(home, "settings.json") }
    let(:refused) do
      [{ "settings.json" => claim }, { "#{home}/../#{File.basename(home)}/settings.json" => claim }, { "#{home}/notes.json" => claim },
       { victim => [] }, { victim => claim.merge("entries" => []) }, { victim => claim.merge("entries" => ["x"]) },
       { victim => claim.merge("entries" => [{ "event" => "Stop" }]) }, { victim => claim.merge("created" => "yes") },
       { victim => plugin(["0" * 64]) }, { "#{home}/dota-hooks.ts" => plugin(["zz"]) }, { "#{home}/dota-hooks.ts" => plugin([]) }, []]
    end

    before { write(victim, JSON.generate("hooks" => { "Stop" => [{ "hooks" => [mine] }] })) }

    # @param files [Object]
    # @return [void]
    def recorded(files) = write(record, JSON.generate("version" => 1, "files" => files))

    # @param sha256 [Object]
    # @return [Hash] the record of a plugin
    def plugin(sha256) = { "agent" => "pi", "sha256" => sha256 }

    it "is refused in every shape but the one dota writes" do
      refused.each do |files|
        recorded(files)
        expect { hooks.remove }.to raise_error(Dot::Agent::ConfigError, /not a record dota wrote/), files.inspect
      end
    end

    ["not JSON", "[]", '{"version": 2, "files": {}}', "\xFF"].each do |body|
      it "is refused when it reads #{body.inspect}" do
        write(record, body)
        expect { hooks.installed }.to raise_error(Dot::Agent::ConfigError, /not a record dota wrote/)
      end
    end

    it "is refused when it is a link" do
      recorded({})
      File.rename(record, "#{record}.moved")
      File.symlink("#{record}.moved", record)
      expect { hooks.remove }.to raise_error(Dot::Agent::ConfigError, /symbolic link/)
    end

    it "deletes no plugin whose content it does not name" do
      write(File.join(home, "dota-hooks.ts"), "// mine\n")
      recorded("#{home}/dota-hooks.ts" => plugin(["0" * 64]))
      hooks.remove
      expect(File.read(File.join(home, "dota-hooks.ts"))).to eq("// mine\n")
    end
  end

  describe "removing when nothing was ever added" do
    before { hooks.remove }

    it { expect(err.string).to be_empty }
    it { expect(File.exist?(record)).to be(false) }
  end
end
