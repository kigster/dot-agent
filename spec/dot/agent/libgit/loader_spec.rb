# frozen_string_literal: true

require "rubygems/ext"
require "stringio"
require "tmpdir"

RSpec.describe Dot::Agent::Libgit::Loader do
  subject(:loaded) { load_once }

  let(:root) { Dir.mktmpdir("libgit-loader") }
  let(:memo) { File.join(root, "work/rugged-not-installed") }
  let(:install) { true }
  let(:quiet) { 5 }
  let(:slow) { 5 }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:library) { instance_double(Dot::Agent::Libgit::Library, install: nil) }
  # What each attempt to load it says, in order; the last one stands for all later ones.
  let(:loads) { [false] }

  before { allow(library).to receive(:load).and_return(*loads) }
  after { FileUtils.rm_rf(root) }

  # @return [Boolean]
  def load_once = described_class.new(memo:, install:, reporter:, library:, quiet:, slow:).call

  describe "when it is installed" do
    let(:loads) { [true] }

    it "loads it and installs nothing", :aggregate_failures do
      expect(loaded).to be(true)
      expect(library).not_to have_received(:install)
      expect(err.string).to be_empty
    end
  end

  describe "when it is not" do
    let(:loads) { [false, true] }

    it "installs it and loads it", :aggregate_failures do
      expect(loaded).to be(true)
      expect(library).to have_received(:install).once
      expect(File).not_to exist(memo)
    end

    describe "and it takes its time" do
      let(:quiet) { 0 }

      before { allow(library).to receive(:install) { sleep(0.01) until err.string.include?("installing the rugged gem") } }

      it("says what it is doing") { expect(loaded).to be(true) }
    end

    describe "and another dota is installing it" do
      let(:lock) { FileUtils.mkdir_p(File.dirname(memo)) && File.open("#{memo}.lock", "w") }

      before { lock.flock(File::LOCK_EX) }
      after { lock.close }

      it "leaves that alone and uses git", :aggregate_failures do
        expect(loaded).to be(false)
        expect(library).not_to have_received(:install)
      end
    end

    describe "in a dry run" do
      let(:install) { false }

      it "installs nothing", :aggregate_failures do
        expect(loaded).to be(false)
        expect(library).not_to have_received(:install)
        expect(Dir.children(root)).to be_empty
      end
    end
  end

  describe "when it was installed and does not load" do
    it "says so, and does not build it again", :aggregate_failures do
      expect([loaded, load_once]).to eq([false, false])
      expect(library).to have_received(:install).once
      expect(err.string).to include("it is installed and does not load")
    end
  end

  describe "when it cannot be compiled" do
    before { allow(library).to receive(:install).and_raise(Gem::Ext::BuildError, "cmake is missing") }

    it "says no and nothing else, and tries again the next time", :aggregate_failures do
      expect([loaded, err.string, File.exist?(memo)]).to eq([false, "", false])
      load_once
      expect(library).to have_received(:install).twice
    end

    describe "after a long while" do
      let(:slow) { -1 }

      it "says so, and does not try again", :aggregate_failures do
        expect([loaded, load_once]).to eq([false, false])
        expect(library).to have_received(:install).once
        expect(err.string).to include("rugged could not be installed (Gem::Ext::BuildError), so dota uses git")
      end

      it "tries again with another Ruby or another dota" do
        FileUtils.mkdir_p(File.dirname(memo))
        File.write(memo, "ruby 3.0.0\n")
        loaded
        expect(library).to have_received(:install).once
      end
    end
  end
end
