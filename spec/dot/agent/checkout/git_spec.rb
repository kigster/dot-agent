# frozen_string_literal: true

require "tmpdir"
require_relative "profile_repository"

RSpec.describe Dot::Agent::Checkout::Git do
  subject(:clone) { described_class.new(grace: 0.3).clone(repository, into:) }

  include_context "with a hermetic git"

  let(:into) { File.join(root, "clone").tap { Dir.mkdir(it, 0o700) } }
  let(:repository) { Dot::Agent::Checkout::Repository.new(location:) }
  let(:location) { ProfileRepository.shared }

  describe "with a repository that exists" do
    before { clone }

    it { expect(File.file?(File.join(into, ".dot-agent.yml"))).to be(true) }
  end

  describe "with a repository that does not exist" do
    let(:location) { File.join(root, "nowhere.git") }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError, /git clone of .*nowhere\.git failed \(exit 128\): fatal/) }
  end

  describe "when git echoes a URL with credentials on STDERR" do
    let(:location) { "https://github.com/alan/profile.git" }
    let(:fake_git) { "echo \"fatal: unable to access 'https://alan:s3cret@github.com/x' via ghp_TOKEN@host\" >&2\nexit 128" }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError, %r{unable to access 'https://\*\*\*@github\.com/x'}) }
    it { expect { clone }.to raise_error(Dot::Agent::ConfigError) { |error| expect(error.message).not_to include("s3cret") } }
  end

  describe "when git says nothing and fails" do
    let(:fake_git) { "exit 3" }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError) { |error| expect(error.message).to end_with("failed (exit 3)") } }
  end

  describe "when git is killed by a signal" do
    let(:fake_git) { "kill -9 $$" }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError, /failed \(killed by signal 9\)\z/) }
  end

  describe "when git is not on PATH" do
    let(:search_path) { File.join(root, "empty") }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError, /git is not on PATH/) }
  end

  describe "when git cannot be started with this argument" do
    let(:location) { "x" * 5_000_000 }

    it { expect { clone }.to raise_error(Dot::Agent::ConfigError, /cannot run git: /) }
  end

  describe "when dota is signalled while git runs" do
    let(:fake_git) { "echo $$ > #{pid_file}\nexec sleep 30" }

    def signal_dota_when_git_runs(signal)
      Thread.new do
        FakeGit.pid_from(pid_file)
        Thread.main.raise(SignalException, signal)
      end
    end

    it "stops git, and passes the signal on" do
      signal_dota_when_git_runs("TERM")
      expect { clone }.to raise_error(SignalException)
      expect(FakeGit.alive?(FakeGit.pid_from(pid_file))).to be(false)
    end

    describe "and git ignores TERM" do
      let(:fake_git) { "trap '' TERM\necho $$ > #{pid_file}\nwhile :; do sleep 0.1; done" }

      it "kills it after the grace period" do
        signal_dota_when_git_runs("TERM")
        expect { clone }.to raise_error(SignalException)
        expect(FakeGit.alive?(FakeGit.pid_from(pid_file))).to be(false)
      end
    end

    describe "and git has already gone" do
      subject(:stopping) { described_class.new(grace: 0.3).send(:stop, gone) }

      let(:gone) { Process.spawn("true").tap { Process.wait(it) } }

      it { is_expected.to be_nil }
    end
  end
end
