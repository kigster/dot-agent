# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require "yaml"

RSpec.describe Dot::Agent::Generator do
  subject(:generator) { described_class.new(paths:, reporter:, prompt: nil, runner:) }

  let(:scratch) { Dir.mktmpdir("dot-agent-generator") }
  let(:home) { File.join(scratch, "home") }
  let(:profile) { File.join(home, ".config", "dot-agent", "profile") }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(home, ".config") }, home:) }
  let(:stream) { CapturedStream.new }
  let(:reporter) { Dot::Agent::Reporter.new(err: stream, color: false) }
  let(:runner) { Dot::Agent::Sources::Runner.new }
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

  before { FileUtils.mkdir_p(home) }

  after { FileUtils.rm_rf(scratch) }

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
    it("makes no commit") { expect(Dir.glob(File.join(profile, ".git", "refs", "heads", "*"))).to be_empty }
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

    it("writes nothing") do
      expect { run }.to raise_error(Dot::Agent::UsageError)
      expect(File).not_to exist(profile)
    end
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

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /breaks the schema/) }

    it("writes nothing") do
      expect { run }.to raise_error(Dot::Agent::ConfigError)
      expect(File).not_to exist(profile)
    end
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

    before { run }

    it { expect(File).not_to exist(File.join(home, ".config")) }
    it { expect(stream.string).to include("dry run: nothing written", "config/configuration.yml", ".dot-agent.yml") }
    it("does not suggest a commit") { expect(stream.string).not_to include("next:") }
  end

  describe "a profile somewhere other than the default" do
    let(:profile) { File.join(scratch, "my profile") }
    let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(home, ".config") }, home:).with(profile:) }

    before { run }

    it { expect(File).to exist(File.join(profile, ".dot-agent.yml")) }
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

    it("leaves it alone") do
      expect { run }.to raise_error(Dot::Agent::ConfigError)
      expect(Dir.children(profile)).to eq(%w[mine.txt])
    end
  end

  describe "over a symbolic link" do
    before do
      FileUtils.mkdir_p([File.dirname(profile), File.join(scratch, "target")])
      File.symlink(File.join(scratch, "target"), profile)
    end

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /already exists/) }

    it("writes nothing through it") do
      expect { run }.to raise_error(Dot::Agent::ConfigError)
      expect(Dir.children(File.join(scratch, "target"))).to be_empty
    end
  end

  describe "without git" do
    let(:runner) { instance_double(Dot::Agent::Sources::Runner) }

    before { allow(runner).to receive(:capture).and_raise(Errno::ENOENT) }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git is not on PATH.*generate needs git/) }

    it("writes nothing") do
      expect { run }.to raise_error(Dot::Agent::ConfigError)
      expect(File).not_to exist(File.join(home, ".config"))
    end
  end

  describe "with a git that fails its version check" do
    let(:runner) { instance_double(Dot::Agent::Sources::Runner) }

    before { allow(runner).to receive(:capture).and_return(["", "broken", instance_double(Process::Status, success?: false)]) }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git --version failed/) }
  end

  # The profile is a git repository or it is nothing: no half-made directory
  # stays behind to make the retry refuse.
  describe "when git init fails" do
    let(:runner) { instance_double(Dot::Agent::Sources::Runner) }
    let(:succeeded) { instance_double(Process::Status, success?: true) }
    let(:failed) { instance_double(Process::Status, success?: false) }

    before do
      allow(runner).to receive(:capture).with("git", "--version").and_return(["git version 2", "", succeeded])
      allow(runner).to receive(:capture).with("git", "init", "--quiet", profile).and_return(["", "init refused\n", failed])
    end

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git init .* failed: init refused/) }

    it("removes what it made") do
      expect { run }.to raise_error(Dot::Agent::ConfigError)
      expect(File).not_to exist(profile)
    end

    describe "into an empty directory that was there already" do
      before { FileUtils.mkdir_p(profile) }

      it("keeps the directory and empties it") do
        expect { run }.to raise_error(Dot::Agent::ConfigError)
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
