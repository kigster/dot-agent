# frozen_string_literal: true

require "stringio"
require "tmpdir"

# `Rollback` removes a tree with `rm_rf`. That is safe only because the
# generator refuses a destination that holds anything before it writes a byte,
# so the rollback never sees somebody else's files. These examples pin both
# halves: what the rollback removes, and that it cannot be reached for a
# destination the generator refused.
RSpec.describe Dot::Agent::Publish::Rollback do
  subject(:rollback) { described_class.new(directory:, existed:) }

  let(:scratch) { Dir.mktmpdir("dot-agent-rollback") }
  let(:directory) { File.join(scratch, "profile") }

  before do
    FileUtils.mkdir_p(File.join(directory, "config"))
    File.write(File.join(directory, "config", "configuration.yml"), "sources: []\n")
  end

  after { FileUtils.rm_rf(scratch) }

  describe "when the directory did not exist before the run" do
    let(:existed) { false }

    before { rollback.call }

    it { expect(File).not_to exist(directory) }
  end

  describe "when the directory was there, empty, before the run" do
    let(:existed) { true }

    before { rollback.call }

    it { expect(File).to exist(directory) }
    it { expect(Dir.children(directory)).to be_empty }
  end

  describe "a destination that already holds something" do
    subject(:publication) do
      Dot::Agent::Publish::Run.new(plan:, paths:, reporter:, prompt: nil, yes: true, github_cli: nil, committer:, pusher: nil)
                              .call { generator.call(flow: "minimal", yes: true) }
    end

    let(:existed) { true }
    let(:paths) { Dot::Agent::Paths.default(env: {}, home: scratch).with(profile: directory) }
    let(:reporter) { Dot::Agent::Reporter.new(err: StringIO.new, color: false) }
    let(:generator) { Dot::Agent::Generator.new(paths:, reporter:, prompt: nil) }
    let(:plan) { Dot::Agent::Publish::Plan.parse(name: "config", remote: "git@git.example.com:alan/config.git") }
    let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil, commit: nil) }
    let(:mine) { File.join(directory, "mine.txt") }

    let!(:refusal) do
      File.write(mine, "mine")
      allow(described_class).to receive(:new).and_call_original
      publication
    rescue Dot::Agent::ConfigError => e
      e
    end

    it { expect(refusal).to be_a(Dot::Agent::ConfigError) }
    it { expect(refusal.message).to include('already exists; generate never writes over it') }
    it("builds no rollback") { expect(described_class).not_to have_received(:new) }
    it("attempts no commit") { expect(committer).not_to have_received(:commit) }
    it("leaves what is there") { expect(File.read(mine)).to eq("mine") }
  end
end
