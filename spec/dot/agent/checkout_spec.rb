# frozen_string_literal: true

require "stringio"
require "tmpdir"
require_relative "checkout/profile_repository"

RSpec.describe Dot::Agent::Checkout do
  subject(:checkout) { described_class.call(repo:, paths:, reporter:, dry_run:, git:) }

  let(:root) { Dir.mktmpdir("dot-agent-checkout") }
  let(:profile) { File.join(root, "config", "dot-agent", "profile") }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(root, "config") }, home: root) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:repo) { ProfileRepository.shared }
  let(:dry_run) { false }
  let(:git) { Dot::Agent::Checkout::Git.new }

  after { FileUtils.rm_rf(root) }

  describe "when the profile directory is free" do
    before { checkout }

    it { expect(File.file?(File.join(profile, ".dot-agent.yml"))).to be(true) }
    it { expect(Dir.children(File.dirname(profile))).to eq(["profile"]) }
    it { expect(err.string).to include("Cloned #{repo} into #{profile}", "`dota install`") }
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

  describe "when the destination is a symbolic link" do
    before do
      FileUtils.mkdir_p([File.dirname(profile), File.join(root, "elsewhere")])
      File.symlink(File.join(root, "elsewhere"), profile)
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

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, /cannot place the profile at #{Regexp.escape(profile)}/) }
  end

  describe "when the user interrupts the clone" do
    let(:git) do
      Class.new do
        def clone(_repository, into:)
          Dir.mkdir(into)
          raise Interrupt
        end
      end.new
    end

    it { expect { checkout }.to raise_error(Dot::Agent::Interrupted, /nothing was written/) }

    it "removes the scratch directory" do
      expect { checkout }.to raise_error(Dot::Agent::Interrupted)
      expect(Dir.children(File.dirname(profile))).to be_empty
    end
  end

  describe "when the clone is not a profile" do
    let(:git) do
      Class.new do
        def clone(_repository, into:) = Dir.mkdir(into)
      end.new
    end

    it { expect { checkout }.to raise_error(Dot::Agent::ConfigError, %r{no \.dot-agent\.yml and no config/configuration\.yml}) }

    it "removes the scratch directory" do
      expect { checkout }.to raise_error(Dot::Agent::ConfigError)
      expect(Dir.children(File.dirname(profile))).to be_empty
    end
  end

  describe "when the repository is blank" do
    let(:repo) { "  " }

    it { expect { checkout }.to raise_error(Dot::Agent::UsageError, /needs the repository/) }
  end
end
