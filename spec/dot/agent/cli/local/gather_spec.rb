# frozen_string_literal: true

require "fileutils"

# `dota local gather` from the command line, then the install of what it
# gathered. What it takes and leaves is in gather_spec.rb.
RSpec.describe "dota local gather", type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:profile) { File.join(home, ".config/dot-agent/profile") }

  before do
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "CODEX_HOME" => File.join(home, ".codex"),
      "DOT_AGENT_ROOT" => File.join(home, ".local/share/dot-agent"), "AGENTS_DIR" => File.join(home, ".agents"),
      "CLAUDE_DIR" => File.join(home, ".claude") }.each { |name, value| set_environment_variable(name, value) }
    install_profile(home, "# mine\nsources: []\n")
    %w[.codex/skills/pdf .claude/skills/tidy .grok/skills/notes].each do |folder|
      FileUtils.mkdir_p(File.join(home, folder))
      File.write(File.join(home, folder, "SKILL.md"), "---\nname: #{File.basename(folder)}\n---\n")
    end
  end

  # @param words [String]
  # @return [void]
  def dota(words) = run_command_and_stop("dota #{words}", fail_on_error: false)

  # @return [Array<String>] the gathered skills, `vendor/name`
  def gathered = Dir.glob("*/*", base: File.join(profile, "src/vendor/skills")).sort

  describe "without options" do
    before { dota("local gather") }

    it { is_expected.to have_exit_status(0) }
    it { expect(gathered).to eq(%w[claude/tidy codex/pdf grok/notes]) }
    it("keeps the comments of the configuration") { expect(File.read(File.join(profile, "config/configuration.yml"))).to start_with("# mine\nsources:\n") }
    it("writes nothing to STDOUT") { expect(command.stdout).to be_empty }

    it "lets install put them in ~/.agents" do
      dota("install --no-executables")
      expect(Dir.children(File.join(home, ".agents/skills"))).to include("notes", "pdf", "tidy")
    end
  end

  # The person changes their mind before anything is committed, so the original
  # in ~/.agents is the only copy left, and dota has it in its record.
  describe "with a skill in ~/.agents, when the gather is undone after an install" do
    let(:body) { "---\nname: mine\n---\n\nThe only copy.\n" }
    let(:mine) { File.join(home, ".agents/skills/mine/SKILL.md") }
    let(:copies) { Dir.glob("**/mine*/SKILL.md", File::FNM_DOTMATCH, base: File.join(home, ".agents")).map { File.read(File.join(home, ".agents", it)) } }

    before do
      FileUtils.mkdir_p(File.dirname(mine))
      File.write(mine, body)
      publish
      dota("local gather")
      dota("install --no-executables")
      HermeticGit.git(profile, "checkout", "--quiet", "--", ".")
      FileUtils.rm_rf(File.join(profile, "src/vendor"))
      HermeticGit.commit_all(profile) # the file manifest, without which `local remove` refuses
      HermeticGit.git(profile, "push", "--quiet")
    end

    # @return [void]
    def publish
      HermeticGit.git(profile, "init", "--quiet", "--initial-branch", "main")
      File.write(File.join(profile, ".gitignore"), "config/configuration.schema.json\n*.backup.on.*\n")
      HermeticGit.commit_all(profile)
      HermeticGit.git(home, "init", "--quiet", "--bare", File.join(home, "profile.git"))
      HermeticGit.git(profile, "remote", "add", "origin", File.join(home, "profile.git"))
      HermeticGit.git(profile, "push", "--quiet", "-u", "origin", "HEAD")
    end

    ["install --no-executables", "refresh", "local remove --yes"].each do |words|
      it "`dota #{words}` keeps the original, in the backups", :aggregate_failures do
        dota(words)
        expect(command).to have_exit_status(0)
        expect(copies).to eq([body])
        expect(File).not_to exist(mine)
        expect(command.stderr).to match(/mine: .*dota did not write this copy, so it is saved as/)
      end
    end
  end

  describe "with lists" do
    before { dota("local gather --except ~/.grok,#{home}/.codex/skills") }

    it("leaves every directory out") { expect(gathered).to eq(%w[claude/tidy]) }
  end

  describe "with a skill that is not there" do
    before { dota("local gather --skills pdf,nowhere") }

    it { is_expected.to have_exit_status(1) }
    it { expect(gathered).to eq(%w[codex/pdf]) }
    it { expect(command.stderr).to include("dota: not gathered: nowhere") }
  end

  describe "with a directory that is not there" do
    before { dota("local gather --except #{home}/nowhere") }

    it { is_expected.to have_exit_status(64) }
  end

  describe "with --dry-run" do
    before { dota("local gather -n") }

    it { is_expected.to have_exit_status(0) }
    it { expect(gathered).to be_empty }
  end
end
