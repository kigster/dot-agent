# frozen_string_literal: true

require "stringio"
require_relative "../../integration/home"

# The checks the integration test rests on: what counts as a change in a home,
# and what counts as losing a file its user made.
RSpec.describe Integration::Home do
  subject(:home) { described_class.new(room:, name: "desk") }

  let(:scratch) { File.realpath(Dir.mktmpdir("integration-home")) }
  let(:room) { Integration::CleanRoom.new(scratch:, out: StringIO.new) }

  before { home.write("notes/mine.md", "mine\n") }

  after { FileUtils.remove_entry(scratch) }

  its(:root) { is_expected.to eq(File.join(scratch, "homes", "desk")) }

  describe "#environment" do
    subject(:environment) { room.environment(home.environment) }

    it { is_expected.to include("HOME" => home.root) }
    it { is_expected.not_to include("XDG_CONFIG_HOME", "CODEX_HOME") }

    it "names no path in the real home" do
      expect(environment.except("PATH", "GEM_PATH").values).not_to include(a_string_including(Dir.home))
    end
  end

  describe "#snapshot" do
    subject(:changes) { home.changes_since(before) }

    let!(:before) { home.snapshot }

    it { is_expected.to be_empty }

    {
      "a changed file" => [-> { it.write("notes/mine.md", "yours\n") }, "changed notes/mine.md"],
      "a new hidden file" => [-> { it.write("notes/.new", "") }, "added notes/.new"],
      "a removed file" => [-> { File.delete(it.path("notes/mine.md")) }, "removed notes/mine.md"],
      "a changed mode" => [-> { File.chmod(0o755, it.path("notes/mine.md")) }, "changed notes/mine.md"],
      "a file swapped for a link to its twin" => [
        lambda { |desk|
          File.rename(desk.path("notes/mine.md"), desk.path("twin"))
          File.symlink("../twin", desk.path("notes/mine.md"))
        }, "changed notes/mine.md"
      ]
    }.each do |what, (change, report)|
      context "with #{what}" do
        before { change.call(home) }

        it { is_expected.to include(report) }
      end
    end
  end

  describe "#lost" do
    subject { home.lost }

    before { home.keep("notes/mine.md") }

    it { is_expected.to be_empty }

    context "when the file is gone" do
      before { File.delete(home.path("notes/mine.md")) }

      it { is_expected.to eq(["notes/mine.md is gone"]) }
    end

    context "when a byte of it changed" do
      before { home.write("notes/mine.md", "mine") }

      it { is_expected.to eq(["notes/mine.md changed"]) }
    end

    context "when a link stands in its place" do
      before do
        File.rename(home.path("notes/mine.md"), home.path("twin"))
        File.symlink("../twin", home.path("notes/mine.md"))
      end

      it { is_expected.to eq(["notes/mine.md is gone"]) }
    end

    context "when a command moved it where it says it does" do
      before do
        File.rename(home.path("notes/mine.md"), home.path("notes/saved.md"))
        home.moved("notes/mine.md", "notes/saved.md")
      end

      it { is_expected.to be_empty }
    end
  end
end
