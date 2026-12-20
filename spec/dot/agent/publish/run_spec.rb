# frozen_string_literal: true

require "stringio"

# The messages and the choices of one publication, with git and gh replaced:
# the real ones are exercised through the CLI.
RSpec.describe Dot::Agent::Publish::Run do
  subject(:run) { described_class.new(plan:, paths:, reporter:, prompt:, yes: true, github_cli:, committer:, pusher:).call { created << true } }

  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:profile) { "/work/my profile" }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/work").with(profile:) }
  let(:remote) { "git@git.example.com:alan/config.git" }
  let(:plan) { Dot::Agent::Publish::Plan.parse(name: "config", remote:) }
  let(:prompt) { nil }
  let(:created) { [] }
  let(:succeeded) { instance_double(Process::Status, success?: true) }
  let(:failed) { instance_double(Process::Status, success?: false) }
  let(:pushed) { Dot::Agent::Publish::Result.new(status: failed, out: "", err: "fatal: no route\n") }
  let(:origin) { false }
  let(:github_cli) { instance_double(Dot::Agent::Publish::Gh) }
  let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil, commit: nil, file_count: 3, branch: "main") }
  let(:pusher) { instance_double(Dot::Agent::Publish::Pusher, push: pushed, origin?: origin) }

  describe "when the push fails and origin was never added" do
    it "names both commands, escaped" do
      expect { run }.to raise_error(Dot::Agent::ConfigError, %r{To retry: git -C /work/my\\ profile remote add origin git@git\.example\.com:alan/config\.git && git -C /work/my\\ profile push -u origin HEAD})
    end
  end

  describe "when the push fails after origin was added" do
    let(:origin) { true }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, %r{To retry: git -C /work/my\\ profile push -u origin HEAD\z}) }
    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /fatal: no route/) }
  end

  describe "when the push works" do
    let(:pushed) { Dot::Agent::Publish::Result.new(status: succeeded, out: "", err: "") }

    before { run }

    it { expect(created).to eq([true]) }
    it { expect(err.string).to include("published the profile to git@git.example.com:alan/config.git\n") }
    it { expect(err.string).to include("`dota install --profile /work/my\\ profile`") }
    it { expect(err.string).to include("on another machine: `dota checkout git@git.example.com:alan/config.git`") }
    it { expect(err.string).not_to include("(private)") }
  end

  describe "when gh cannot say the URL of the repository it created" do
    let(:remote) { nil }
    let(:created_ok) { Dot::Agent::Publish::Result.new(status: succeeded, out: "", err: "") }
    let(:github_cli) do
      instance_double(Dot::Agent::Publish::Gh, signed_in!: nil, login: "alan-turing", exists?: false, create: created_ok, url: nil)
    end

    before { run }

    it { expect(err.string).to include("on another machine: `dota checkout URL` (URL: see `gh repo view alan-turing/config`)") }
    it { expect(err.string).to include("published the profile to alan-turing/config (private)") }
  end

  describe "when a signal arrives before anything is published" do
    let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil).tap { allow(it).to receive(:commit).and_raise(Interrupt) } }

    it { expect { run }.to raise_error(Dot::Agent::Interrupted, "interrupted before anything was published") }
  end
end
