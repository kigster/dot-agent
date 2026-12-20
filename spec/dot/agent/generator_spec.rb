# frozen_string_literal: true

require "fileutils"
require "find"
require "open3"
require "tmpdir"
require "yaml"

RSpec.describe Dot::Agent::Generator do
  subject(:generator) { described_class.new(paths:, reporter:, prompt: nil) }

  let(:scratch) { Dir.mktmpdir("dot-agent-generator") }
  let(:home) { File.join(scratch, "home") }
  let(:profile) { File.join(home, ".config", "dot-agent", "profile") }
  let(:env) { { "XDG_CONFIG_HOME" => File.join(home, ".config") } }
  let(:paths) { Dot::Agent::Paths.default(env:, home:) }
  let(:real_git) { Open3.capture2("sh", "-c", "command -v git").first.strip }
  # A shell script that stands in for git while an example runs, or nil to use the real one.
  let(:git_script) { nil }
  let(:stream) { CapturedStream.new }
  let(:reporter) { Dot::Agent::Reporter.new(err: stream, color: false) }
  let(:flow) { "curated" }
  let(:answers) { nil }
  let(:dry_run) { false }
  let(:run) { generator.call(flow:, answers:, yes: false, dry_run:) }
  let(:configuration) { YAML.safe_load_file(File.join(profile, "config", "configuration.yml")) }
  let(:instructions) { File.read(File.join(profile, "config", "AGENTS.md")) }

  # @return [Array<String>] every file in the profile, outside its .git
  def profile_files
    Dir.glob("**/*", File::FNM_DOTMATCH, base: profile).reject { it == ".git" || it.start_with?(".git/") }
       .select { File.file?(File.join(profile, it)) }.sort
  end

  # @param name [String]
  # @param body [String]
  # @return [String] the file's path
  def answers_file(name, body) = File.join(scratch, name).tap { File.write(it, body) }

  # @param root [String] the tree to record
  # @return [Hash{String => Array}] everything under the root,
  #   by path: its type, mode, and content or link target, so "nothing
  #   changed" is byte for byte, and a link counts as a link
  def snapshot(root = scratch)
    Find.find(root).to_h do |path|
      stat = File.lstat(path)
      detail = if stat.symlink? then File.readlink(path)
               elsif stat.file? then File.binread(path)
               end
      [path.delete_prefix(root), [stat.ftype, stat.mode, detail]]
    end
  end

  # A failure after the profile directory was made removes it. The empty
  # parents `mkdir_p` made on the way stay, as they would after any `mkdir -p`,
  # so this compares what holds data: files and links.
  #
  # @param root [String]
  # @return [Hash{String => Array}] the snapshot without its directories
  def files_only(root = scratch) = snapshot(root).reject { |_, (type, *)| type == "directory" }

  # @return [Exception, nil] what the run raised, so an example can then look at what it left
  def attempt
    run
    nil
  rescue StandardError => e
    e
  end

  # Runs the generator expecting a refusal, and checks that it left the
  # scratch directory exactly as it found it.
  #
  # @param error [Class]
  # @param message [Regexp, nil]
  def expect_refusal_to_change_nothing(error, message = nil)
    before = snapshot
    expect { run }.to raise_error(*[error, message].compact)
    expect(snapshot).to eq(before)
  end

  # @param body [String] the text of an executable named git, put first on PATH
  def install_git(body)
    bin = File.join(scratch, "fake-bin")
    FileUtils.mkdir_p(bin)
    File.write(File.join(bin, "git"), "#!/bin/sh\n#{body}")
    File.chmod(0o755, File.join(bin, "git"))
    ENV["PATH"] = "#{bin}:#{ENV.fetch("PATH")}"
  end

  # @return [Boolean] whether the profile has a commit
  def committed? = Open3.capture3("git", "-C", profile, "rev-parse", "--verify", "-q", "HEAD").last.success?

  before { FileUtils.mkdir_p(home) }

  around do |example|
    path = ENV.fetch("PATH")
    example.run
  ensure
    ENV["PATH"] = path
    FileUtils.rm_rf(scratch)
  end

  describe "the curated flow" do
    before { run }

    it { expect(File.stat(profile).mode & 0o777).to eq(0o700) }
    it { expect(File).to be_directory(File.join(profile, ".git")) }
    it { expect(YAML.safe_load_file(File.join(profile, ".dot-agent.yml"))).to eq("schema_version" => 1, "type" => "personal-profile") }
    it { expect(configuration).to eq(YAML.safe_load_file(paths.example_config)) }
    it { expect(File.read(paths.config_file)).to start_with("# yaml-language-server: $schema=./configuration.schema.json") }
    it { expect(profile_files).to include(".dot-agent.yml", "config/configuration.schema.json", "context/forbidden-identities.md", "src/skills/.gitkeep", "src/plugins/.gitkeep") }
    it("copies none of the gem's skills") { expect(profile_files.grep(/SKILL\.md/)).to be_empty }
    it("keeps the schema copy out of git") { expect(File.read(File.join(profile, ".gitignore"))).to include("config/configuration.schema.json") }
    it("makes no commit") { expect(committed?).to be(false) }
    it { expect(instructions).to include("## Tools this profile installs", "alock acquire", "openlanes") }
    it { expect(stream.string).to include("created ~/.config/dot-agent/profile") }
    it { expect(stream.string).to include("dota install --dry-run") }
    it("names no --profile for the default location") { expect(stream.string).not_to include("--profile") }
  end

  describe "the template text" do
    before { run }

    it("names the tool and the marker") { expect(File.read(File.join(profile, "README.md"))).to include("`dota install`", "`.dot-agent.yml`") }
    it("starts the instructions in the profile's own words") { expect(instructions).to start_with("# Personal instructions") }
  end

  describe "the minimal flow" do
    let(:flow) { "minimal" }

    before { run }

    it { expect(configuration).to include("sources" => [], "executables" => [], "agents" => []) }
    it { expect(instructions).not_to include("## Tools this profile installs") }
  end

  describe "the custom flow with nobody at a terminal" do
    let(:flow) { "custom" }

    it { expect { run }.to raise_error(Dot::Agent::UsageError, /nobody at a terminal/) }

    it("writes nothing") { expect_refusal_to_change_nothing(Dot::Agent::UsageError, /nobody at a terminal/) }
  end

  describe "no flow and nobody at a terminal" do
    let(:flow) { nil }

    it { expect { run }.to raise_error(Dot::Agent::UsageError, /--flow curated or minimal/) }
  end

  describe "--yes" do
    let(:flow) { nil }
    let(:run) { generator.call(yes: true) }

    before { run }

    it { expect(configuration.fetch("sources").map { it["name"] }).to include("bundled", "google-cloud-data") }
  end

  describe "the custom flow from an answers file" do
    let(:answers) do
      answers_file("answers.yml", "flow: custom\nbundled: true\ngoogle-cloud-data: false\nprivate-skills: true\nprivate-plugins: false\nexecutables: false\n")
    end
    let(:flow) { nil }

    before { run }

    it { expect(configuration.fetch("sources").map { it["name"] }).to eq(%w[bundled private-skills]) }
    it { expect(configuration.fetch("executables")).to eq([]) }
  end

  describe "an answers file holding a whole configuration" do
    let(:answers) { answers_file("mine.yml", "sources:\n  - name: mine\n    type: skills\n    local: src/skills\n") }

    before { run }

    it { expect(configuration).to eq("sources" => [{ "name" => "mine", "type" => "skills", "local" => "src/skills" }]) }
  end

  describe "an answers file holding a configuration that breaks the schema" do
    let(:answers) { answers_file("bad.yml", "sources:\n  - name: mine\n    type: skills\n    local: ../elsewhere\n") }

    before { answers }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /breaks the schema/) }

    it("writes nothing") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /breaks the schema/) }
  end

  describe "an answers file that is not a mapping" do
    let(:answers) { answers_file("list.yml", "- curated\n") }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /expected a mapping of answers/) }
  end

  describe "an empty answers file" do
    let(:answers) { answers_file("empty.yml", "") }

    before { run }

    it { expect(configuration).to eq(YAML.safe_load_file(paths.example_config)) }
  end

  describe "an answers file that is missing" do
    let(:answers) { File.join(scratch, "nowhere.yml") }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /nowhere\.yml/) }
  end

  describe "an answers file that is not YAML" do
    let(:answers) { answers_file("broken.yml", "a: [1\n") }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /broken\.yml/) }
  end

  describe "--dry-run" do
    let(:dry_run) { true }

    it("leaves the scratch directory byte for byte as it was") do
      before = snapshot
      run
      expect(snapshot).to eq(before)
    end

    it("reports what it would write") do
      run
      expect(stream.string).to include("dry run: nothing written", "config/configuration.yml", ".dot-agent.yml")
    end

    it("does not suggest a commit") do
      run
      expect(stream.string).not_to include("next:")
    end
  end

  describe "a profile somewhere other than the default" do
    let(:profile) { File.join(scratch, "my profile") }
    let(:paths) { Dot::Agent::Paths.default(env:, home:).with(profile:) }

    before { run }

    it { expect(File).to exist(File.join(profile, ".dot-agent.yml")) }
    it("writes nothing at the default location") { expect(File).not_to exist(File.join(home, ".config")) }
    it { expect(stream.string).to match(/dota install --profile .*my\\ profile/) }
  end

  describe "into an empty directory" do
    before do
      FileUtils.mkdir_p(profile)
      run
    end

    it { expect(File).to exist(File.join(profile, ".dot-agent.yml")) }
    it { expect(File.stat(profile).mode & 0o777).to eq(0o700) }
  end

  describe "over a profile that exists" do
    before do
      FileUtils.mkdir_p(profile)
      File.write(File.join(profile, "mine.txt"), "mine")
    end

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /already exists; generate never writes over it/) }
    it("leaves it alone") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /already exists/) }
  end

  describe "over a regular file" do
    before do
      FileUtils.mkdir_p(File.dirname(profile))
      File.write(profile, "not a directory")
    end

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /already exists; generate never writes over it/) }
    it("leaves the file intact") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /already exists/) }
  end

  describe "over a symbolic link to a directory" do
    before do
      FileUtils.mkdir_p([File.dirname(profile), File.join(scratch, "target")])
      File.symlink(File.join(scratch, "target"), profile)
    end

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /already exists/) }
    it("writes nothing through it and keeps the link") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /already exists/) }
  end

  # File.exist? follows the link and says no; only File.symlink? sees it. Without that
  # guard the destination is treated as free, and the rollback would delete the link.
  describe "over a dangling symbolic link" do
    before do
      FileUtils.mkdir_p(File.dirname(profile))
      File.symlink(File.join(scratch, "nowhere"), profile)
    end

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /already exists; generate never writes over it/) }
    it("keeps the link, dangling, and creates nothing behind it") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /already exists/) }
  end

  describe "without git" do
    before do
      FileUtils.mkdir_p(File.join(scratch, "empty-bin"))
      ENV["PATH"] = File.join(scratch, "empty-bin")
    end

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git is not on PATH.*generate needs git/) }
    it("writes nothing") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /generate needs git/) }
  end

  describe "with a git that fails its version check" do
    before { install_git("echo broken >&2\nexit 1\n") }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git --version failed/) }
    it("writes nothing") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /git --version failed/) }
  end

  # The profile is a git repository or it is nothing: no half-made directory
  # stays behind to make the retry refuse.
  describe "when git init fails" do
    before { install_git("[ \"$1\" = init ] || exec #{real_git} \"$@\"\necho 'init refused' >&2\nexit 1\n") }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git init .* failed: init refused/) }

    it("removes what it made") do
      before = files_only
      attempt
      expect(File).not_to exist(profile)
      expect(files_only).to eq(before)
    end

    describe "into an empty directory that was there already" do
      before { FileUtils.mkdir_p(profile) }

      it("keeps the directory, empty") do
        expect { run }.to raise_error(Dot::Agent::ConfigError)
        expect(Dir.children(profile)).to be_empty
      end
    end
  end

  # `git init` succeeds, then the schema the generator copies vanishes, as a
  # disk or permission failure would: everything made so far goes.
  describe "when a step after git init fails" do
    let(:resources) { File.join(scratch, "resources") }
    let(:paths) { Dot::Agent::Paths.default(env: env.merge("DOT_AGENT_RESOURCES" => resources), home:) }

    before do
      FileUtils.cp_r(Dot::Agent::Paths.default(env: {}, home:).resources, resources)
      install_git("#{real_git} \"$@\" || exit $?\n[ \"$1\" = init ] && rm -f #{resources}/configuration.schema.json\nexit 0\n")
    end

    it { expect { run }.to raise_error(SystemCallError, /configuration\.schema\.json/) }

    it "leaves nothing behind" do
      before = files_only(home)
      attempt
      expect(File).not_to exist(profile)
      expect(files_only(home)).to eq(before)
    end

    describe "into an empty directory that was there already" do
      before { FileUtils.mkdir_p(profile) }

      it "keeps the directory, empty" do
        expect { run }.to raise_error(SystemCallError)
        expect(Dir.children(profile)).to be_empty
      end
    end
  end

  # The generated profile starts life valid: both validators accept it.
  describe "the profile it makes" do
    before { run }

    it { expect { Dot::Agent::ConfigurationSchema.new(paths.config_schema).validate!(configuration) }.not_to raise_error }
    it { expect(Dot::Agent::Sources.validate(configuration)).to be_truthy }
  end
end
