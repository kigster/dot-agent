# frozen_string_literal: true

require "stringio"
require "tmpdir"

# The messages and the choices of one publication, with git and gh replaced:
# the real ones are exercised through the CLI.
RSpec.describe Dot::Agent::Publish::Run do
  subject(:run) { described_class.new(plan:, paths:, reporter:, consent:, github_cli:, committer:, pusher:, contents:, env: {}).call { create_profile } }

  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:scratch) { Dir.mktmpdir("dot-agent-run") }
  let(:profile) { File.join(scratch, "my profile") }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/work").with(profile:) }
  let(:remote) { "git@git.example.com:alan/config.git" }
  let(:plan) { Dot::Agent::Publish::Plan.parse(repo: remote) }
  let(:created) { [] }
  let(:succeeded) { instance_double(Process::Status, success?: true) }
  let(:failed) { instance_double(Process::Status, success?: false) }
  let(:pushed) { Dot::Agent::Publish::Result.new(status: failed, out: "", err: "fatal: no route\n") }
  let(:contents) { instance_double(Dot::Agent::Publish::Contents, read: nil) }
  let(:consent) { instance_double(Dot::Agent::Publish::Consent, given?: true) }
  let(:github_cli) { instance_double(Dot::Agent::Publish::Gh) }
  let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil, commit: nil, file_count: 3, branch: "main") }
  let(:pusher) { instance_double(Dot::Agent::Publish::Pusher, push: pushed, origin?: false) }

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
    let(:pusher) { instance_double(Dot::Agent::Publish::Pusher, push: pushed, origin?: true) }

    it { expect { run }.to raise_error(Dot::Agent::ConfigError, %r{To retry: git -C \S+/my\\ profile push -u origin HEAD\z}) }
    it { expect { run }.to raise_error(Dot::Agent::ConfigError, /fatal: no route/) }
  end

  describe "when the push works" do
    let(:pushed) { Dot::Agent::Publish::Result.new(status: succeeded, out: "", err: "") }

    before { run }

    it "says 'published the profile to', checks the created", :aggregate_failures do
      expect(created).to eq([true])
      expect(err.string).to include("published the profile to git@git.example.com:alan/config.git\n")
      expect(err.string).to include("next: `dota configure --profile #{profile.shellescape}`")
      expect(err.string).to include("on another machine: `dota local clone git@git.example.com:alan/config.git`")
      expect(err.string).not_to include("(private)")
    end
  end

  describe "when an overwrite is refused by git" do
    let(:contents) do
      instance_double(Dot::Agent::Publish::Contents, read: Dot::Agent::Publish::Occupant.new(branch: "trunk", commit: "abc123", problems: ["no .dot-agent.yml"]))
    end

    it "retries under the name of the branch, and only over the commit that was seen" do
      expect { run }.to raise_error(Dot::Agent::ConfigError, %r{branch -m trunk && git -C \S+/my\\ profile push -u --force-with-lease\\=trunk:abc123 origin HEAD\z})
    end
  end

  describe "when the owner gives up" do
    let(:consent) { instance_double(Dot::Agent::Publish::Consent, given?: false) }

    before { run }

    it { expect(created).to be_empty }
    it { expect(err.string).to include("nothing was created, cloned or pushed\n") }
    it { expect(pusher).not_to have_received(:push) }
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

  describe "when a signal arrives while gh creates the repository at an address" do
    let(:remote) { "git@github.com:alan-turing/config" }
    let(:contents) { instance_double(Dot::Agent::Publish::Contents).tap { allow(it).to receive(:read).and_raise(Dot::Agent::Publish::Unreachable, "no") } }
    let(:github_cli) do
      instance_double(Dot::Agent::Publish::Gh, visibility: nil, create_arguments: %w[repo create github.com/alan-turing/config --private])
        .tap { allow(it).to receive(:create).and_raise(Interrupt) }
    end

    it "names all three steps" do
      expect { run }.to raise_error(Dot::Agent::Interrupted, %r{run `gh repo create github.com/alan-turing/config --private` \(skip it if the repository is there\), `git -C .* remote add origin .* push -u origin HEAD`})
    end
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
