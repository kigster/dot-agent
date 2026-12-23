# frozen_string_literal: true

require "stringio"
require "tmpdir"

# `NewDirectory#remove` removes a tree with `rm_rf`. These examples pin both
# halves of why that is safe: what it puts back, and that it never touches a
# destination that held something before the run.
RSpec.describe Dot::Agent::NewDirectory do
  subject(:destination) { described_class.new(directory) }

  let(:scratch) { Dir.mktmpdir("dot-agent-new-directory") }
  let(:directory) { File.join(scratch, "made", "on the way", "profile") }

  # @return [void]
  def fill
    destination.create
    FileUtils.mkdir_p(File.join(directory, "config"))
    File.write(File.join(directory, "config", "configuration.yml"), "sources: []\n")
  end

  after { FileUtils.rm_rf(scratch) }

  describe "when nothing was there" do
    before { fill }

    it { is_expected.to be_free }
    it { expect(File.stat(directory).mode & 0o777).to eq(0o700) }

    it "removes the directory and the parents it made" do
      destination.remove
      expect(Dir.children(scratch)).to be_empty
    end

    it "keeps a parent somebody else has used since" do
      File.write(File.join(scratch, "made", "theirs"), "x")
      destination.remove
      expect(Dir.children(File.join(scratch, "made"))).to eq(["theirs"])
    end
  end

  # Without the shield the signal is raised in the middle of the removal.
  describe "when another signal arrives while it removes" do
    before do
      fill
      allow(FileUtils).to receive(:rm_rf).and_call_original
      allow(FileUtils).to receive(:rm_rf).with(directory).and_wrap_original do |original, path|
        %w[TERM HUP].each { Process.kill(it, Process.pid) }
        sleep 0.1
        original.call(path)
      end
    end

    it "finishes the removal", :aggregate_failures do
      expect { destination.remove }.not_to raise_error
      expect(Dir.children(scratch)).to be_empty
    end
  end

  describe "when an empty directory was there" do
    before do
      FileUtils.mkdir_p(directory)
      File.chmod(0o755, directory)
      fill
      destination.remove
    end

    it { expect(Dir.children(directory)).to be_empty }
    it("gives it its mode back") { expect(File.stat(directory).mode & 0o777).to eq(0o755) }
  end

  { "a directory that holds something" => ->(path) { FileUtils.mkdir_p(path) && File.write(File.join(path, "mine.txt"), "mine") },
    "a file" => ->(path) { FileUtils.mkdir_p(File.dirname(path)) && File.write(path, "mine") },
    "a link to an empty directory" => ->(path) { FileUtils.mkdir_p([File.dirname(path), "#{path}-target"]) && File.symlink("#{path}-target", path) },
    "a dangling link" => ->(path) { FileUtils.mkdir_p(File.dirname(path)) && File.symlink("nowhere", path) } }.each do |what, make|
    describe "when #{what} was there" do
      before { make.call(directory) }

      it { is_expected.not_to be_free }

      it "removes nothing" do
        before = Dir.glob("**/*", base: scratch)
        destination.remove
        expect(Dir.glob("**/*", base: scratch)).to eq(before)
      end
    end
  end

  describe "a destination that already holds something" do
    subject(:publication) do
      Dot::Agent::Publish::Run.new(plan:, paths:, reporter:, consent: nil, github_cli: nil, committer:, pusher: nil).call { generator.call }
    end

    let(:paths) { Dot::Agent::Paths.default(env: {}, home: scratch).with(profile: directory) }
    let(:reporter) { Dot::Agent::Reporter.new(err: StringIO.new, color: false) }
    let(:generator) { Dot::Agent::Generator.new(paths:, reporter:) }
    let(:plan) { Dot::Agent::Publish::Plan.parse(repo: "git@git.example.com:alan/config.git") }
    let(:committer) { instance_double(Dot::Agent::Publish::Committer, identity!: nil, commit: nil) }
    let(:mine) { File.join(directory, "mine.txt") }

    let!(:refusal) do
      FileUtils.mkdir_p(directory)
      File.write(mine, "mine")
      publication
    rescue Dot::Agent::ConfigError => e
      e
    end

    it { expect(refusal).to be_a(Dot::Agent::ConfigError) }
    it { expect(refusal.message).to include('already exists; generate never writes over it') }
    it("attempts no commit") { expect(committer).not_to have_received(:commit) }
    it("leaves what is there") { expect(File.read(mine)).to eq("mine") }
  end
end
