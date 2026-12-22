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

  def run(*arguments)
    UnloadUnused::CLI.new(["--claude-dir", claude_dir, *arguments], output: output).run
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
      allow(Open3).to receive(:capture2).and_raise(Errno::ENOENT)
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
    end
  end

  describe "a plugin that works without being called" do
    before do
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
    before { FileUtils.mkdir_p(claude_dir) }

    it "reports an empty history and changes nothing" do
      expect(run).to eq(0)
      expect(output.string).to include("0 transcripts, oldest never", "Nothing changed.")
    end

    it "writes no settings file" do
      run
      expect(File).not_to exist(settings_path)
    end

    it "fails to restore when no backup exists" do
      expect(run("--restore-backup")).to eq(1)
      expect(output.string).to include("No backup found")
    end
  end
end
