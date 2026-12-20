# frozen_string_literal: true

require "stringio"
require "tmpdir"
require_relative "checkout/profile_repository"

RSpec.describe Dot::Agent::Checkout do
  subject(:checkout) { described_class.call(repo:, paths:, reporter:, dry_run:, git:) }

  include_context "with a hermetic git"

  let(:profile) { File.join(root, "config", "dot-agent", "profile") }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(root, "config") }, home: root) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:repo) { ProfileRepository.shared }
  let(:dry_run) { false }
  let(:git) { Dot::Agent::Checkout::Git.new }

  describe "when the profile directory is free" do
    before { checkout }

    it { expect(File.file?(File.join(profile, ".dot-agent.yml"))).to be(true) }
    it { expect(Dir.children(File.dirname(profile))).to eq(["profile"]) }
    it { expect(err.string).to include("Cloned #{repo} into #{profile}", "`dota install`") }

    describe "the mode of the directory, under a permissive umask" do
      around do |example|
        previous = File.umask(0o022)
        example.run
      ensure
        File.umask(previous)
      end

      it { expect(File.stat(profile).mode & 0o777).to eq(0o700) }
    end
  end

  describe "when --profile names a directory outside the default one" do
    let(:paths) { Dot::Agent::Paths.default(env: {}, home: root).with(profile: File.join(root, "mine")) }

    before { checkout }

    it { expect(err.string).to include("dota config validate --profile #{File.join(root, "mine")}") }
  end

  describe "when it is a dry run" do
    let(:dry_run) { true }
    let(:git) { instance_double(Dot::Agent::Checkout::Git) }

    before { checkout }

    it { expect(err.string).to include("Would clone #{repo} into #{profile}", "nothing cloned") }
    it { expect(File.exist?(File.join(root, "config"))).to be(false) }
  end

  describe "when the destination is a file" do
    before do
      FileUtils.mkdir_p(File.dirname(profile))
      File.write(profile, "a file")
    end

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /#{Regexp.escape(profile)} is a file/) }
  end

  describe "when the destination is a symbolic link to a directory" do
    before do
      FileUtils.mkdir_p([File.dirname(profile), File.join(root, "elsewhere")])
      File.symlink(File.join(root, "elsewhere"), profile)
    end

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /symbolic link/) }
  end

  describe "when the destination is a dangling symbolic link" do
    before do
      FileUtils.mkdir_p(File.dirname(profile))
      File.symlink(File.join(root, "nowhere"), profile)
    end

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /symbolic link/) }
  end

  describe "when the destination holds more than a few names" do
    before do
      FileUtils.mkdir_p(profile)
      %w[a b c d e f g].each { FileUtils.touch(File.join(profile, it)) }
    end

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /holds a, b, c, d, e and 2 more/) }
  end

  describe "when a parent of the destination is a file" do
    before { File.write(File.join(root, "config"), "a file") }

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /cannot create #{Regexp.escape(File.dirname(profile))}/) }
  end

  describe "when the directory above the profile cannot be written to" do
    before do
      FileUtils.mkdir_p(File.dirname(profile))
      File.chmod(0o500, File.dirname(profile))
    end

    after { File.chmod(0o700, File.dirname(profile)) }

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /cannot create a scratch directory beside #{Regexp.escape(profile)}/) }
  end

  describe "when a signal reaches dota during the clone" do
    let(:git) do
      FakeGit::Scripted.new(lambda do |into|
        FileUtils.touch(File.join(into, "half-a-clone"))
        raise SignalException, "TERM"
      end)
    end

    it { expect { checkout }.to raise_error(Dot::Agent::Interrupted, /nothing was written/) }

    it "removes the scratch directory and the parents it made" do
      expect { checkout }.to raise_error(Dot::Agent::Interrupted)
      expect(Dir.children(root)).not_to include("config")
    end
  end

  describe "when the user presses Ctrl-C during the clone" do
    let(:git) { FakeGit::Scripted.new(->(_into) { raise Interrupt }) }

    it { expect { checkout }.to raise_error(Dot::Agent::Interrupted) }
  end

  describe "when the clone fails and the config directory already existed" do
    let(:repo) { File.join(root, "nowhere.git") }

    before { FileUtils.mkdir_p(File.join(root, "config")) }

    it "removes only the directories it made" do
      expect { checkout }.to raise_error(Dot::Agent::ConfigError)
      expect(Dir.children(File.join(root, "config"))).to be_empty
    end
  end

  describe "when the clone is not a profile" do
    let(:git) { FakeGit::Scripted.new(->(_into) {}) }

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, %r{no \.dot-agent\.yml and no config/configuration\.yml}) }

    it "removes the scratch directory" do
      expect { checkout }.to raise_error(Dot::Agent::ConfigError)
      expect(Dir.children(root)).not_to include("config")
    end
  end

  describe "when a directory with files appears at the destination during the clone" do
    let(:git) do
      FakeGit::Scripted.new(lambda do |into|
        File.write(File.join(into, ".dot-agent.yml"), "")
        FileUtils.mkdir_p(File.join(into, "config"))
        File.write(File.join(into, "config", "configuration.yml"), "")
        FileUtils.mkdir_p(profile)
        File.write(File.join(profile, "theirs"), "keep")
      end)
    end

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /something appeared at #{Regexp.escape(profile)}/) }

    it "keeps what appeared" do
      expect { checkout }.to raise_error(Dot::Agent::ConfigError)
      expect(File.read(File.join(profile, "theirs"))).to eq("keep")
    end
  end

  describe "when the clone cannot be moved into place for another reason" do
    let(:git) do
      FakeGit::Scripted.new(lambda do |into|
        File.write(File.join(into, ".dot-agent.yml"), "")
        FileUtils.mkdir_p(File.join(into, "config"))
        File.write(File.join(into, "config", "configuration.yml"), "")
        File.chmod(0o500, File.dirname(profile))
      end)
    end

    after { File.chmod(0o700, File.dirname(profile)) }

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /cannot move the clone into #{Regexp.escape(profile)}/) }
  end

  describe "when the repository is blank" do
    let(:repo) { "  " }

    it { expect { checkout }.to raise_error(Dot::Agent::UsageError, /needs the repository/) }
  end
end
