# frozen_string_literal: true

require "stringio"
require "tmpdir"

# The messages and the choices of one publication, with git and gh replaced:
# the real ones are exercised through the CLI.
RSpec.describe Dot::Agent::Publish::Run do
  subject(:run) { described_class.new(plan:, paths:, reporter:, github_cli:, committer:, pusher:).call { create_profile } }

  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:scratch) { Dir.mktmpdir("dot-agent-run") }
  let(:profile) { File.join(scratch, "my profile") }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/work").with(profile:) }
  let(:remote) { "git@git.example.com:alan/config.git" }
  let(:plan) { Dot::Agent::Publish::Plan.parse(repo: remote || "config") }
  let(:created) { [] }
  let(:succeeded) { instance_double(Process::Status, success?: true) }
  let(:failed) { instance_double(Process::Status, success?: false) }
  let(:pushed) { Dot::Agent::Publish::Result.new(status: failed, out: "", err: "fatal: no route\n") }
  let(:origin) { false }
  let(:github_cli) { instance_double(Dot::Agent::Publish::Gh) }
  let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil, commit: nil, file_count: 3, branch: "main") }
  let(:pusher) { instance_double(Dot::Agent::Publish::Pusher, push: pushed, origin?: origin) }

  after { FileUtils.rm_rf(scratch) }

  # What the generator would have written.
  def create_profile
    created << true
    FileUtils.mkdir_p(profile)
    File.write(File.join(profile, "config.yml"), "sources: []\n")
  end

  describe "when the push fails and origin was never added" do
    it "names both commands, escaped" do
      expect { run }.to raise_error(Dot::Agent::ConfigError, %r{To retry: git -C \S+/my\\ profile remote add origin git@git\.example\.com:alan/config\.git && git -C \S+/my\\ profile push -u origin HEAD})
    end
  end

  describe "when the push fails after origin was added" do
    let(:origin) { true }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, %r{To retry: git -C \S+/my\\ profile push -u origin HEAD\z}) }
    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /fatal: no route/) }
  end

  describe "when the push works" do
    let(:pushed) { Dot::Agent::Publish::Result.new(status: succeeded, out: "", err: "") }

    before { run }

    it { expect(created).to eq([true]) }
    it { expect(err.string).to include("published the profile to git@git.example.com:alan/config.git\n") }
    it { expect(err.string).to include("next: `dota configure --profile #{profile.shellescape}`") }
    it { expect(err.string).to include("on another machine: `dota local clone git@git.example.com:alan/config.git`") }
    it { expect(err.string).not_to include("(private)") }
  end

  describe "when gh cannot say the URL of the repository it created" do
    let(:remote) { nil }
    let(:github_cli) do
      instance_double(Dot::Agent::Publish::Gh, signed_in!: nil, login: "alan-turing", exists?: false, url: nil,
                                               create: Dot::Agent::Publish::Result.new(status: succeeded, out: "", err: ""))
    end

    before { run }

    it { expect(err.string).to include("on another machine: `dota local clone URL` (URL: see `gh repo view alan-turing/config`)") }
    it { expect(err.string).to include("published the profile to alan-turing/config (private)") }
  end

  describe "when the create fails and gh cannot say whether the repository exists" do
    let(:remote) { nil }
    let(:github_cli) do
      instance_double(Dot::Agent::Publish::Gh, signed_in!: nil, login: "alan-turing", create: pushed,
                                               create_arguments: %w[repo create alan-turing/config --private]).tap do |cli|
        allow(cli).to receive(:exists?).and_invoke(->(_slug) { false }, ->(_slug) { raise Dot::Agent::ConfigError, "offline" })
      end
    end

    it "falls back to the create command" do
      expect { run }.to raise_error(Dot::Agent::ConfigError, %r{To retry: gh repo create alan-turing/config --private})
    end
  end

  describe "when a signal arrives before anything is published" do
    let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil).tap { allow(it).to receive(:commit).and_raise(Interrupt) } }

    it { expect { run }.to raise_error(Dot::Agent::Interrupted, "interrupted before anything was published; nothing is left behind") }

    it("takes the profile back") do
      expect { run }.to raise_error(Dot::Agent::Interrupted)
      expect(File).not_to exist(profile)
    end
  end

  describe "when a signal arrives after the commit" do
    let(:pusher) { instance_double(Dot::Agent::Publish::Pusher).tap { allow(it).to receive(:push).and_raise(SignalException, "TERM") } }

    it { expect { run }.to raise_error(Dot::Agent::Interrupted, /the profile is committed in .* and may not be published\. To publish it, run `git -C /) }

    it("keeps the profile") do
      expect { run }.to raise_error(Dot::Agent::Interrupted)
      expect(File).to exist(profile)
    end
  end

  describe "when a signal arrives while gh creates the repository" do
    let(:remote) { nil }
    let(:github_cli) do
      instance_double(Dot::Agent::Publish::Gh, signed_in!: nil, login: "alan-turing", exists?: false,
                                               create_arguments: %w[repo create alan-turing/config --private]).tap do |cli|
        allow(cli).to receive(:create).and_raise(Interrupt)
      end
    end

    it { expect { run }.to raise_error(Dot::Agent::Interrupted, %r{run `gh repo create alan-turing/config --private`.*If gh had already created}) }
  end

  describe "when the commit fails" do
    let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil).tap { allow(it).to receive(:commit).and_raise(Dot::Agent::ConfigError, "git commit failed: no") } }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /git commit failed: no\nnothing was published, and the generated profile was removed/) }

    it "removes the profile it made" do
      expect { run }.to raise_error(Dot::Agent::ConfigError)
      expect(File).not_to exist(profile)
    end

    describe "into a directory that was there already, empty" do
      before { FileUtils.mkdir_p(profile) }

      it "empties it and keeps it" do
        expect { run }.to raise_error(Dot::Agent::ConfigError)
        expect(Dir.children(profile)).to be_empty
      end
    end
  end
end
