# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Checkout::Parents do
  subject(:parents) { described_class.new(deep) }

  let(:root) { Dir.mktmpdir("dot-agent-parents") }
  let(:deep) { File.join(root, "a", "b", "c") }

  after { FileUtils.rm_rf(root) }

  describe "#create" do
    before { parents.create }

    it { expect(File.directory?(deep)).to be(true) }
  end

  describe "#remove" do
    describe "when some of the directories were already there" do
      before do
        FileUtils.mkdir_p(File.join(root, "a"))
        parents.create
        parents.remove
      end

      it { expect(Dir.children(root)).to eq(["a"]) }
      it { expect(Dir.children(File.join(root, "a"))).to be_empty }
    end

    describe "when something was put in a directory it made" do
      before do
        parents.create
        FileUtils.touch(File.join(deep, "keep"))
        parents.remove
      end

      it { expect(File.exist?(File.join(deep, "keep"))).to be(true) }
    end

    describe "when nothing was created" do
      it { expect { parents.remove }.not_to raise_error }
    end
  end

  describe "#create when a path component is a file" do
    before { File.write(File.join(root, "a"), "a file") }

    it { expect { parents.create }.to raise_error(Dot::Agent::ConfigError, /cannot create #{Regexp.escape(deep)}/) }
  end

  describe "#create when the path ends at a dangling link" do
    subject(:parents) { described_class.new(File.join(root, "link")) }

    before { File.symlink(File.join(root, "nowhere"), File.join(root, "link")) }

    it { expect { parents.create }.to raise_error(Dot::Agent::ConfigError) }
  end
end
