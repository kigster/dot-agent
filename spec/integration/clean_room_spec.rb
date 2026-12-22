# frozen_string_literal: true

require "rubygems/package"
require "stringio"
require_relative "../../integration/clean_room"

# What every check of both tests rests on. The gems installed here are tiny
# stand-ins, and the directory that plays the machine's real gems is empty.
RSpec.describe Integration::CleanRoom do
  subject(:room) { described_class.new(scratch:, gem_file:, out:, gem_path: [elsewhere]) }

  let(:root) { File.realpath(Dir.mktmpdir("clean-room")) }
  let(:scratch) { File.join(root, "scratch") }
  let(:elsewhere) { File.join(root, "elsewhere") }
  let(:out) { StringIO.new }
  let(:executables) { %w[dota pr-review-labels] }
  let(:gem_file) { File.join(root, "dot-agent-1.0.0.gem").tap { |file| Dir.chdir(root) { Gem::Package.build(stand_in, true, false, file) } } }
  let(:stand_in) do
    Gem::Specification.new("dot-agent", "1.0.0") do |spec|
      spec.summary = "stand-in"
      spec.authors = ["Alan Turing"]
      spec.bindir = "exe"
      spec.executables = executables
      spec.files = executables.map { "exe/#{it}" }
    end
  end

  before do
    FileUtils.mkdir_p([scratch, elsewhere, File.join(root, "exe")])
    executables.each { File.write(File.join(root, "exe", it), "") }
  end

  after { FileUtils.remove_entry(root) }

  describe "#install_gem" do
    it "says both commands come from the scratch install" do
      room.install_gem
      expect(out.string).to include("ok  dota is the one this gem installed", "ok  pr-review-labels is the one this gem installed")
    end

    # A `dota` on the machine must not stand in for the one the gem lost.
    %w[dota pr-review-labels].each do |lost|
      context "when the gem ships no #{lost}, and the machine has one" do
        let(:executables) { %w[dota pr-review-labels] - [lost] }

        before { room.path("stubs/#{lost}").then { FileUtils.mkdir_p(File.dirname(it)) && File.write(it, "", perm: 0o755) } }

        it { expect { room.install_gem }.to raise_error(described_class::Failure, /\A#{lost} is the one this gem installed: .*stubs/) }
      end
    end
  end

  describe "#expect" do
    it { expect { room.expect("so", true) }.not_to raise_error }
    it { expect { room.expect("so", false) }.to raise_error(described_class::Failure, "so") }
    it { expect { room.expect("so", false, because: "why") }.to raise_error(described_class::Failure, "so: why") }

    # `expect "all", list.all? do ... end` gives the block to `expect`, and `all?` is true without one.
    it { expect { room.expect("so", true) { false } }.to raise_error(ArgumentError, /block/) }
  end

  describe "#run" do
    it "counts an exit status it was told to require as a check" do
      room.run("sh", "-c", "exit 78", status: 78)
      expect(out.string).to include("ok  sh -c exit 78 exits 78")
    end
  end
end
