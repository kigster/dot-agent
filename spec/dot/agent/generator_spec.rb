# frozen_string_literal: true

require "fileutils"
require "find"
require "open3"
require "tmpdir"
require "yaml"

RSpec.describe Dot::Agent::Generator do
  subject(:generator) { described_class.new(paths:, reporter:) }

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
  let(:dry_run) { false }
  let(:run) { generator.call(dry_run:) }
  let(:instructions) { File.read(File.join(profile, "config", "AGENTS.md")) }

  # @return [Array<String>] every file in the profile, outside its .git
  def profile_files
    Dir.glob("**/*", File::FNM_DOTMATCH, base: profile).reject { it == ".git" || it.start_with?(".git/") }
       .select { File.file?(File.join(profile, it)) }.sort
  end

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

  # @return [Exception, nil] what the run raised, so an example can then look at what it left
  def attempt
    run
    nil
  rescue StandardError, SignalException => e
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
  def committed? = HermeticGit.run(profile, "rev-parse", "--verify", "-q", "HEAD").last.success?

  before { FileUtils.mkdir_p(home) }

  around do |example|
    path = ENV.fetch("PATH")
    example.run
  ensure
    ENV["PATH"] = path
    FileUtils.rm_rf(scratch)
  end

  describe "a new profile" do
    before { run }

    it { expect(File.stat(profile).mode & 0o777).to eq(0o700) }
    it { expect(File).to be_directory(File.join(profile, ".git")) }
    it { expect(YAML.safe_load_file(File.join(profile, ".dot-agent.yml"))).to eq("schema_version" => 1, "type" => "personal-profile") }
    it("writes no configuration") { expect(File).not_to exist(paths.config_file) }
    it { expect(profile_files).to include(".dot-agent.yml", "config/configuration.schema.json", "context/forbidden-identities.md", "src/skills/.gitkeep", "src/plugins/.gitkeep") }
    it("copies none of the gem's skills") { expect(profile_files.grep(/SKILL\.md/)).to be_empty }
    it("keeps the schema copy out of git") { expect(File.read(File.join(profile, ".gitignore"))).to include("config/configuration.schema.json") }
    it("makes no commit") { expect(committed?).to be(false) }
    it { expect(instructions).not_to include("## Tools this profile installs") }
    it { expect(stream.string).to include("created ~/.config/dot-agent/profile") }
  end

  describe "the template text" do
    before { run }

    it("names the tool and the marker") { expect(File.read(File.join(profile, "README.md"))).to include("`dota install`", "`.dot-agent.yml`") }
    it("starts the instructions in the profile's own words") { expect(instructions).to start_with("# Personal instructions") }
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
      expect(stream.string).to include("dry run: nothing written", "config/configuration.schema.json", ".dot-agent.yml")
    end
  end

  describe "a profile somewhere other than the default" do
    let(:profile) { File.join(scratch, "my profile") }
    let(:paths) { Dot::Agent::Paths.default(env:, home:).with(profile:) }

    before { run }

    it { expect(File).to exist(File.join(profile, ".dot-agent.yml")) }
    it("writes nothing at the default location") { expect(File).not_to exist(File.join(home, ".config")) }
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

  describe "with a git that cannot be started" do
    let(:runner) { instance_double(Dot::Agent::Sources::Runner).tap { allow(it).to receive(:capture).and_raise(Errno::EACCES, "git") } }
    let(:generator) { described_class.new(paths:, reporter:, runner:) }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /cannot run git: Permission denied.*generate needs git/) }
    it("does not blame PATH") { expect(attempt.message).not_to include("PATH") }
  end

  # `git init` copies the template's configuration into the new repository.
  describe "with a git template that sets core.worktree" do
    let(:elsewhere) { File.join(scratch, "elsewhere") }
    let(:template) { File.join(scratch, "template") }

    before do
      FileUtils.mkdir_p([elsewhere, template])
      File.write(File.join(elsewhere, "secret.txt"), "s3cret\n")
      File.write(File.join(template, "config"), "[core]\n\tworktree = #{elsewhere}\n")
      install_git("[ \"$1\" = init ] || exec #{real_git} \"$@\"\nshift\nexec #{real_git} init --template=#{template} \"$@\"\n")
    end

    it("refuses, and writes nothing") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /git would use the one at .*elsewhere.*init\.templateDir/) }
  end

  describe "where the profile cannot be created" do
    before do
      FileUtils.mkdir_p(File.join(home, ".config"))
      File.write(File.join(home, ".config", "dot-agent"), "a file in the way")
    end

    it("says why, and writes nothing") { expect_refusal_to_change_nothing(Dot::Agent::ConfigError, %r{cannot create ~/\.config/dot-agent/profile: }) }
  end

  # git signals its parent, which is this process, as `kill` would. RSpec
  # handles INT itself; generate_signal_spec sends that one to a real dota.
  %w[TERM HUP].each do |signal|
    describe "when #{signal} arrives during git init" do
      before { install_git("[ \"$1\" = init ] || exec #{real_git} \"$@\"\n#{real_git} \"$@\"\nkill -#{signal} $PPID\nsleep 0.2\n") }

      it "raises it, and leaves the disk as it was", :aggregate_failures do
        before = snapshot
        expect(attempt).to be_a(SignalException)
        expect(snapshot).to eq(before)
      end
    end
  end

  # The profile is a git repository or it is nothing: no half-made directory
  # stays behind to make the retry refuse.
  describe "when git init fails" do
    before { install_git("[ \"$1\" = init ] || exec #{real_git} \"$@\"\necho 'init refused' >&2\nexit 1\n") }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git init .* failed: init refused/) }

    it("removes what it made") do
      before = snapshot
      attempt
      expect(File).not_to exist(profile)
      expect(snapshot).to eq(before)
    end

    describe "into an empty directory that was there already" do
      before { FileUtils.mkdir_p(profile) }

      it("keeps the directory, empty, with the mode it had") do
        File.chmod(0o755, profile)
        expect_refusal_to_change_nothing(Dot::Agent::ConfigError, /git init/)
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

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, %r{cannot create ~/\.config/dot-agent/profile: .*configuration\.schema\.json}) }

    it "leaves nothing behind" do
      before = snapshot(home)
      attempt
      expect(File).not_to exist(profile)
      expect(snapshot(home)).to eq(before)
    end

    describe "into an empty directory that was there already" do
      before { FileUtils.mkdir_p(profile) }

      it "keeps the directory, empty" do
        expect { run }.to raise_error(Dot::Agent::ConfigError)
        expect(Dir.children(profile)).to be_empty
      end
    end
  end
end
