# frozen_string_literal: true

require "rubygems/ext"
require "stringio"
require "tmpdir"

RSpec.describe Dot::Agent::Libgit::Loader do
  subject(:loaded) { described_class.new(memo:, install:, reporter:, load:, installer:, quiet:, slow:).call }

  let(:root) { Dir.mktmpdir("libgit-loader") }
  let(:memo) { File.join(root, "work/rugged-not-installed") }
  let(:install) { true }
  let(:quiet) { 5 }
  let(:slow) { 5 }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:there) { [] }
  let(:load) { -> { there.any? || raise(LoadError, "cannot load such file -- rugged") } }
  let(:installer) { instance_double(Proc, call: []) }

  after { FileUtils.rm_rf(root) }

  describe "when it is installed" do
    let(:there) { [true] }

    it "loads it and installs nothing", :aggregate_failures do
      expect(loaded).to be(true)
      expect(installer).not_to have_received(:call)
      expect(err.string).to be_empty
    end
  end

  describe "when it is not" do
    let(:installer) { -> { there.push(true) && [File.join(root, "gem/lib")] } }

    after { $LOAD_PATH.delete(File.join(root, "gem/lib")) }

    it "installs it, and finds it under Bundler", :aggregate_failures do
      expect(loaded).to be(true)
      expect($LOAD_PATH).to include(File.join(root, "gem/lib"))
      expect(File).not_to exist(memo)
    end

    describe "and takes its time" do
      let(:quiet) { 0 }
      let(:installer) {
        -> {
          sleep(0.01) until err.string.include?("installing the rugged gem")
          there.push(true) && []
        }
      }

      it("says what it is doing") { expect(loaded).to be(true) }
    end

    describe "in a dry run" do
      let(:install) { false }

      it("installs nothing") { expect([loaded, there, err.string]).to eq([false, [], ""]) }
    end
  end

  describe "when it cannot be compiled" do
    let(:installer) { instance_double(Proc) }

    before { allow(installer).to receive(:call).and_raise(Gem::Ext::BuildError, "cmake is missing") }

    it "says no and nothing else, and tries again the next time", :aggregate_failures do
      expect([loaded, err.string, File.exist?(memo)]).to eq([false, "", false])
      described_class.new(memo:, install:, reporter:, load:, installer:).call
      expect(installer).to have_received(:call).twice
    end

    describe "after a long while" do
      let(:slow) { -1 }

      it "says so, and does not try again", :aggregate_failures do
        expect(loaded).to be(false)
        expect(err.string).to include("rugged could not be installed (Gem::Ext::BuildError), so dota uses git")
        expect(described_class.new(memo:, install:, reporter:, load:, installer:).call).to be(false)
        expect(installer).to have_received(:call).once
      end

      it "tries again with another Ruby or another dota" do
        FileUtils.mkdir_p(File.dirname(memo))
        File.write(memo, "ruby 3.0.0\n")
        loaded
        expect(installer).to have_received(:call).once
      end
    end
  end
end
