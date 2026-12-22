# frozen_string_literal: true

require "fileutils"
require "stringio"
require "tmpdir"

# Linker#claim is the gate in front of a bundle copy: it lets a copy land
# only where nothing is, or where dota's own unedited copy is.
RSpec.describe Dot::Agent::Sources::Linker do
  subject(:linker) { described_class.new(manifest:, reporter:, labels:, dry_run: false, local: %w[mine]) }

  let(:tmp) { File.realpath(Dir.mktmpdir("linker")) }
  let(:plugins) { File.join(tmp, "plugins") }
  let(:dest) { File.join(plugins, "a-bundle") }
  let(:manifest) { Dot::Agent::Sources::Manifest.new(File.join(tmp, "manifest.json")) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:labels) { Dot::Agent::Sources::Labels.new(work: tmp, home: tmp) }
  let(:output) { err.string }

  before do
    FileUtils.mkdir_p([plugins, File.join(tmp, "bundle")])
    File.write(File.join(tmp, "bundle", "plugin.json"), "{}")
  end

  after { FileUtils.rm_rf(tmp) }

  # @param owner [String]
  # @param with [Linker]
  # @return [String, nil] what claim returned
  def copy(owner, with: linker, body: owner)
    with.claim(File.join(tmp, "bundle"), dest, owner:) do
      FileUtils.mkdir_p(dest)
      File.write(File.join(dest, "plugin.json"), body)
    end
  end

  describe "#claim where nothing is" do
    it { expect(copy("up")).to eq(dest) }

    it "records the copy" do
      copy("up")
      expect(manifest.owner(dest)).to eq("up")
    end
  end

  describe "#claim over a bundle somebody made by hand" do
    before do
      FileUtils.mkdir_p(dest)
      File.write(File.join(dest, "x"), "mine\n")
    end

    it { expect(copy("up")).to be_nil }

    it "writes nothing into it" do
      copy("up")
      expect(Dir.children(dest)).to eq(%w[x])
    end

    it "says why" do
      copy("up")
      expect(output).to include("a-bundle already exists and was not put there by dota; left alone")
    end
  end

  describe "#claim over a recorded copy somebody edited" do
    before do
      copy("up")
      File.write(File.join(dest, "plugin.json"), "edited\n")
    end

    it { expect(copy("up", with: described_class.new(manifest:, reporter:, labels:, dry_run: false))).to be_nil }

    it "keeps the edit and says why" do
      copy("up", with: described_class.new(manifest:, reporter:, labels:, dry_run: false))
      expect([File.read(File.join(dest, "plugin.json")), output]).to match(["edited\n", /was changed after dota installed it/])
    end
  end

  describe "#claim by a second source in one run" do
    before { copy("up") }

    it { expect(copy("other")).to be_nil }

    it "keeps the first copy and says so" do
      copy("other")
      expect([File.read(File.join(dest, "plugin.json")), output]).to match(["up", /up installed it first this run, kept that copy/])
    end
  end

  describe "#claim after the profile's own source took the name" do
    before { copy("mine") }

    it { expect(copy("up")).to be_nil }

    it "says the profile wins" do
      copy("up")
      expect(output).to include("a-bundle: the profile's mine takes precedence over up")
    end
  end
end
