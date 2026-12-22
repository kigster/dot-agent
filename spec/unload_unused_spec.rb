# frozen_string_literal: true

require "json"
require "stringio"
require "tmpdir"
require_relative "../resources/skills/unload-unused/scripts/unload_unused"

# The script is exercised against a throwaway ~/.claude: real settings.json,
# real plugin and skill directories, real transcripts. Its whole job is reading
# those files and rewriting one of them, so a mocked filesystem would prove
# nothing.
RSpec.describe "resources/skills/unload-unused/scripts/unload_unused.rb" do # rubocop:disable RSpec/DescribeClass
  let(:home) { Dir.mktmpdir("unload-unused") }
  let(:claude_dir) { File.join(home, ".claude") }
  let(:settings_path) { File.join(claude_dir, "settings.json") }
  let(:output) { StringIO.new }
  let(:errors) { StringIO.new }
  let(:long_ago) { Time.now - (90 * 86_400) }

  around do |example|
    original_home = Dir.home
    ENV["HOME"] = home
    example.run
  ensure
    ENV["HOME"] = original_home
    FileUtils.remove_entry(home)
  end

  # @param path [String] relative to the fake ~/.claude
  # @param body [String, Hash] a Hash is written as JSON
  # @return [String] the absolute path
  def write(path, body = "")
    full = File.join(claude_dir, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, body.is_a?(String) ? body : JSON.generate(body))
    full
  end

  # @param name [String]
  # @param installed [Time]
  # @return [void]
  def skill(name, installed: long_ago)
    write("skills/#{name}/SKILL.md", "---\nname: #{name}\n---\n")
    File.utime(installed, installed, File.join(claude_dir, "skills", name))
  end

  # @param ids [Array<String>] marketplace plugin ids, all enabled and installed
  # @param installed [Time]
  # @return [void]
  def plugins(*ids, installed: long_ago)
    records = ids.to_h do |id|
      path = File.join(claude_dir, "plugins", "cache", id)
      FileUtils.mkdir_p(path)
      [id, [{ "scope" => "user", "installPath" => path, "installedAt" => installed.utc.iso8601 }]]
    end
    write("plugins/installed_plugins.json", { "plugins" => records })
    write("settings.json", JSON.pretty_generate("theme" => "dark", "enabledPlugins" => ids.to_h { |id| [id, true] }))
  end

  # @param lines [Array<String>] raw transcript lines
  # @return [void]
  def transcript(*lines)
    write("projects/some-project/session.jsonl", lines.join("\n"))
  end

  # A history that shows something in use, without which nothing is unloaded.
  #
  # @return [void]
  def some_history = transcript("<command-name>/something-else</command-name>")

  # Puts an `rg` that ends this way first on PATH.
  #
  # @param status [Integer]
  # @param printed [String]
  # @return [void]
  def fake_ripgrep(status, printed = "")
    bin = File.join(home, "bin")
    FileUtils.mkdir_p(bin)
    File.write(File.join(bin, "rg"), "#!/bin/sh\nprintf '%s' '#{printed}'\nexit #{status}\n", perm: 0o755)
    allow(Open3).to receive(:capture3).and_wrap_original do |original, _rg, *rest|
      original.call(File.join(bin, "rg"), *rest)
    end
  end

  # @return [Integer] exit status
  def run(*) = UnloadUnused::CLI.start(["--claude-dir", claude_dir, *], output:, errors:)

  # @return [Hash{String => Integer}] settings.json and every file beside it, with their permission bits
  def modes
    Dir.children(claude_dir).grep(/\Asettings/).sort.to_h { |file| [file, File.stat(File.join(claude_dir, file)).mode & 0o777] }
  end

  def settings
    JSON.parse(File.read(settings_path))
  end

  def backups
    Dir.glob("#{settings_path}.unload-unused-backup.*")
  end

  describe "unloading" do
    before do
      plugins("used@market", "idle@market", "tools@market")
      skill("used-skill")
      skill("idle-skill")
      transcript('{"name":"Skill","input":{"skill":"used:helper"}}',
                 '{"name":"Skill","input":{"skill":"used-skill"}}',
                 '{"name":"mcp__plugin_tools_server__search","input":{}}')
    end

    it "switches off the plugin no transcript mentions and keeps the rest" do
      expect(run).to eq(0)
      expect(settings["enabledPlugins"]).to eq("used@market" => true, "idle@market" => false, "tools@market" => true)
    end

    it "switches off the skill no transcript mentions" do
      run
      expect(settings["skillOverrides"]).to eq("idle-skill" => "off")
    end

    it "keeps unrelated settings and saves a backup of the file it replaced" do
      run
      expect(settings["theme"]).to eq("dark")
      expect(JSON.parse(File.read(backups.first))["enabledPlugins"]).to include("idle@market" => true)
    end

    it "deletes no skill or plugin" do
      run
      expect(File).to exist(File.join(claude_dir, "skills", "idle-skill", "SKILL.md"))
      expect(Dir).to exist(File.join(claude_dir, "plugins", "cache", "idle@market"))
    end

    it "skips what an earlier run already switched off" do
      2.times { run }
      expect(output.string.scan("UNLOAD 1 skills").size).to eq(1)
      expect(backups.size).to eq(1)
    end

    it "counts usage without ripgrep" do
      allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT)
      run
      expect(settings["enabledPlugins"]).to include("used@market" => true, "idle@market" => false)
    end

    it "survives a transcript that vanishes while the history is measured" do
      allow(File).to receive(:mtime).and_raise(Errno::ENOENT)
      expect(run("-n")).to eq(0)
      expect(output.string).to include("oldest never")
    end

    context "with --dry-run" do
      let!(:settings_before) { File.read(settings_path) }

      before { run("-n") }

      it "changes nothing" do
        expect(File.read(settings_path)).to eq(settings_before)
        expect(backups).to be_empty
      end

      it "says what it would unload" do
        expect(output.string).to include("UNLOAD 1 skills", "idle-skill", "Nothing changed (dry run).")
      end
    end

    context "with --restore-backup after a run" do
      before { run }

      it "puts the previous settings back" do
        expect(run("--restore-backup")).to eq(0)
        expect(settings).to eq(JSON.parse(File.read(backups.first)))
      end

      it "keeps every edit made since, to other settings and to what the run switched off" do
        later = settings.merge("hooks" => { "Stop" => [] }, "skillOverrides" => { "idle-skill" => "name-only" })
        later["enabledPlugins"]["new@market"] = false
        write("settings.json", later)
        run("--restore-backup")
        expect(settings).to eq(later.merge("enabledPlugins" => later["enabledPlugins"].merge("idle@market" => true)))
      end

      it "undoes a run once" do
        2.times { run("--restore-backup") }
        expect(output.string).to include("Put back 2 entries", "No run to undo", "The last saved copy of the whole file is #{backups.first}")
      end

      it "changes nothing with --dry-run, and says what it would put back" do
        expect { run("-n", "--restore-backup") }.not_to(change { [File.read(settings_path), modes] })
        expect(output.string).to include("Would put back 2 entries", "enabledPlugins: true", "no entry in skillOverrides")
      end
    end

    [0o600, 0o664].each do |mode|
      it "keeps mode #{mode.to_s(8)}, for the backup and the record as well" do
        File.chmod(mode, settings_path)
        run
        expect(modes.values).to eq([mode] * 3)
      end
    end

    it "leaves the settings alone when another program writes them meanwhile", :aggregate_failures do
      theirs = JSON.generate("theme" => "light")
      allow(File).to(receive(:realdirpath).and_wrap_original { |original, path| original.call(path).tap { File.write(path, theirs) } })
      expect(run).to eq(1)
      expect([File.read(settings_path), modes.keys]).to eq([theirs, ["settings.json"]])
      expect(errors.string).to include("changed while this ran")
    end

    context "when settings.json is a link into another directory" do
      let(:real) { File.join(home, "dotfiles", "settings.json") }

      before do
        FileUtils.mkdir_p(File.dirname(real))
        FileUtils.mv(settings_path, real)
        File.symlink("../dotfiles/settings.json", settings_path)
        run
      end

      it "changes the file it names, and stays a link", :aggregate_failures do
        expect(File.readlink(settings_path)).to eq("../dotfiles/settings.json")
        expect(JSON.parse(File.read(real))["skillOverrides"]).to eq("idle-skill" => "off")
        expect(Dir.children(File.dirname(real))).to eq(["settings.json"])
      end

      it "stays a link through an undo" do
        run("--restore-backup")
        expect(File).to be_symlink(settings_path)
        expect(JSON.parse(File.read(real))).not_to have_key("skillOverrides")
      end
    end

    { "an rg that fails" => [2, ""], "an rg that fails after a part" => [2, '"skill":"other"'] }.each do |what, (status, printed)|
      it "reads the transcripts itself after #{what}" do
        fake_ripgrep(status, printed)
        run
        expect(settings["enabledPlugins"]).to include("used@market" => true, "idle@market" => false)
        expect(settings["skillOverrides"]).to eq("idle-skill" => "off")
      end
    end
  end

  describe "without evidence" do
    before do
      plugins("idle@market")
      skill("idle-skill")
    end

    { "no transcripts" => nil, "transcripts that record no use" => "{}" }.each do |what, line|
      it "unloads nothing for #{what}", :aggregate_failures do
        transcript(line) if line
        expect { expect(run).to eq(1) }.not_to(change { [File.read(settings_path), modes] })
        expect(errors.string).to match(/\Aunload_unused\.rb: the [01] transcripts .* record no use of anything.*Nothing changed\n\z/)
      end
    end

    context "when a directory of transcripts cannot be read" do
      let(:closed) { File.dirname(write("projects/closed/session.jsonl")) }

      before do
        some_history
        File.chmod(0o000, closed)
      end

      after { File.chmod(0o700, closed) }

      it "unloads nothing", :aggregate_failures do
        expect(run).to eq(1)
        expect(errors.string).to include("cannot read the transcripts in #{closed}")
      end
    end
  end

  describe "a linked directory of transcripts" do
    before do
      skill("used-skill")
      some_history
      FileUtils.mkdir_p(File.join(home, "moved"))
      File.write(File.join(home, "moved", "session.jsonl"), '{"skill":"used-skill"}')
      File.symlink(File.join(home, "moved"), File.join(claude_dir, "projects", "linked"))
    end

    it "counts, with ripgrep and without" do
      run("-n")
      fake_ripgrep(2)
      run("-n")
      expect(output.string.scan(/2 transcripts|used-skill +used 1 times/).size).to eq(4)
    end
  end

  describe "bad input" do
    before do
      some_history
      skill("idle-skill")
    end

    { "a comment" => ["{ // no\n}", /is not valid JSON/], "a trailing comma" => ['{"a": 1,}', /is not valid JSON/],
      "nothing" => ["", /is empty/], "a list" => ["[]", /does not hold a JSON object/],
      "a section that is a list" => ['{"enabledPlugins": []}', /enabledPlugins in settings.json is not/] }.each do |what, (text, message)|
      it "is told in one line when settings.json holds #{what}", :aggregate_failures do
        write("settings.json", text)
        expect(run).to eq(1)
        expect(errors.string.lines).to contain_exactly(message)
        expect(File.read(settings_path)).to eq(text)
      end
    end

    it "is not a null section" do
      write("settings.json", { "enabledPlugins" => nil, "skillOverrides" => nil })
      expect(run).to eq(0)
      expect(settings).to eq("enabledPlugins" => nil, "skillOverrides" => { "idle-skill" => "off" })
    end

    [["--bogus"], ["--grace-days", "soon"], ["undo"]].each do |arguments|
      it "is told in one line for #{arguments.join(" ")}", :aggregate_failures do
        expect(run(*arguments)).to eq(64)
        expect(errors.string.lines).to contain_exactly(/\Aunload_unused\.rb: .*#{arguments.last}.*--help/)
        expect(File).not_to exist(settings_path)
      end
    end

    it "is told in one line for an instruction file that is not there" do
      expect(run("--instructions", File.join(home, "typo.md"))).to eq(1)
      expect(errors.string).to match(/\A.*no such file: .*typo\.md\n\z/)
    end
  end

  describe "a skill whose frontmatter gives it another name" do
    before do
      { "dirname" => "alias", "folder" => '"quoted" # a comment', "idle" => "other", "listed" => "nickname" }.each do |directory, name|
        write("skills/#{directory}/SKILL.md", "---\ndescription: x\nname: #{name}\n---\nname: body\n")
        File.utime(long_ago, long_ago, File.join(claude_dir, "skills", directory))
      end
      write("CLAUDE.md", "Use `nickname`.")
      transcript('{"skill":"alias"}', "<command-name>/folder</command-name>", '{"skill":"body"}')
      run
    end

    it("is in use under either name") { expect(settings["skillOverrides"]).to eq("idle" => "off") }
  end

  describe "without a settings.json" do
    before do
      some_history
      skill("idle-skill")
      run
    end

    it "says that there was nothing to back up, and keeps the new file private", :aggregate_failures do
      expect(output.string).to include("No backup: there was no settings.json before.")
      expect(output.string).not_to include("Backup:")
      expect(modes.values).to all(eq(0o600))
    end

    it "can still be undone" do
      expect(run("--restore-backup")).to eq(0)
      expect(settings).to eq({})
    end
  end

  describe "a plugin that works without being called" do
    before do
      some_history
      plugins("hooked@market", "declared@market", "ruby-lsp@market")
      FileUtils.mkdir_p(File.join(claude_dir, "plugins", "cache", "hooked@market", "hooks"))
      write("plugins/cache/declared@market/.claude-plugin/plugin.json", { "hooks" => {} })
      run
    end

    it "stays loaded, whether it has a hooks directory, a declared hook or a language server" do
      expect(settings["enabledPlugins"].values).to all(be(true))
      expect(output.string).to include("works through hooks or a language server")
    end
  end

  describe "the family of a used skill" do
    before do
      write("settings.json", "{}")
      %w[lanes lanes-run].each { |name| skill(name) }
      transcript("<command-name>/lanes</command-name>")
      run
    end

    it "stays loaded" do
      expect(output.string).to include("belongs to lanes, which is used")
      expect(settings).not_to have_key("skillOverrides")
    end
  end

  describe "a skill an instruction file names" do
    before do
      write("settings.json", "{}")
      some_history
      write("CLAUDE.md", "Start at the `router` skill. Never use `legacy-*` or /other:scoped.")
      %w[router legacy scoped].each { |name| skill(name) }
      run
    end

    it "stays loaded, unless the file only names something longer" do
      expect(settings["skillOverrides"]).to eq("legacy" => "off")
      expect(output.string).to include("named in CLAUDE.md")
    end
  end

  describe "what --keep, the keep file and --instructions cover" do
    before do
      some_history
      plugins("precious@market")
      %w[flagged-a filed-b listed-c].each { |name| skill(name) }
      write("unload-unused.keep", "# families routed to by another skill\nfiled-*\n")
      extra = write("extra.md", "Use `listed-c`.")
      run("--keep", "flagged-*", "--keep", "precious@*", "--instructions", extra)
    end

    it "stays loaded" do
      expect(settings["enabledPlugins"]).to eq("precious@market" => true)
      expect(settings).not_to have_key("skillOverrides")
    end
  end

  describe "anything installed inside the grace period" do
    before do
      some_history
      plugins("fresh@market", installed: Time.now - 86_400)
      skill("fresh-skill", installed: Time.now - (3 * 86_400))
    end

    it "stays loaded" do
      run
      expect(output.string).to include("installed 1 days ago, too new to judge", "installed 3 days ago")
    end

    it "is unloaded once the grace period is waived" do
      run("--grace-days", "0")
      expect(settings["enabledPlugins"]).to eq("fresh@market" => false)
    end
  end

  describe "plugins synced from claude.ai" do
    before do
      some_history
      write("settings.json", { "enabledPlugins" => { "muted@synced" => false } })
      %w[sales sales~g4 muted 3f3b0a2f-3d49-4f51-9ea4-b089f27b3df1].each do |directory|
        FileUtils.mkdir_p(File.join(claude_dir, "plugins", "synced", "bucket", directory, "skills"))
      end
      write("plugins/synced/bucket/sales.meta.json", "{}")
      write("plugins/synced/bucket/named~g2/plugin.json", { "name" => "real-name" })
      write("plugins/synced/bucket/broken/plugin.json", "not json")
      run
    end

    it "are each switched off once, under their own name" do
      expect(settings["enabledPlugins"].keys).to contain_exactly("muted@synced", "sales@synced", "real-name@synced",
                                                                 "broken@synced")
      expect(settings["enabledPlugins"].values).to all(be(false))
    end
  end

  describe "with nothing to work on" do
    before { some_history }

    it "changes nothing" do
      expect(run).to eq(0)
      expect(output.string).to include("1 transcripts", "Nothing changed.")
    end

    it "writes no settings file" do
      run
      expect(File).not_to exist(settings_path)
    end

    it "fails to undo when there was no run" do
      expect(run("--restore-backup")).to eq(1)
      expect(output.string).to include("No run to undo")
    end
  end
end
