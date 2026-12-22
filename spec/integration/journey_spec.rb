# frozen_string_literal: true

require "stringio"
require_relative "../../integration/journey"

# The integration test is worth something only if it goes red. These examples
# give it steps that break, one way each, without building a gem.
RSpec.describe Integration::Journey do
  subject(:journey) { described_class.new(room:, steps:) }

  let(:scratch) { File.realpath(Dir.mktmpdir("integration-journey")) }
  let(:out) { StringIO.new }
  let(:room) { Integration::CleanRoom.new(scratch:, out:) }
  let(:steps) { [step { nil }] }
  let(:failure) { Integration::CleanRoom::Failure }

  # @yield the body of a step, run as the real ones are
  # @return [Integration::Step]
  def step(&) = Integration::Step.new(title: "a step", body: proc(&))

  after { FileUtils.remove_entry(scratch) }

  it "runs the steps in order and numbers them" do
    journey.call
    expect(out.string).to include("# 1/1 a step")
  end

  context "when a step expects what is not so" do
    let(:steps) { [step { room.expect("the sky is green", false) }, step { raise "never reached" }] }

    it { expect { journey.call }.to raise_error(failure, "a step: the sky is green") }
  end

  context "when a step gives its check a block" do
    let(:steps) { [step { room.expect("all are so", [false].all?) { it } }] }

    it { expect { journey.call }.to raise_error(failure, /a step: ArgumentError: .*block/) }
  end

  context "when a step reads what is not there" do
    let(:steps) { [step { desk.snapshot("nowhere") }] }

    it { expect { journey.call }.to raise_error(failure, /a step: Errno::ENOENT: .*nowhere/) }
  end

  context "when a command exits with another status than the step names" do
    let(:steps) { [step { desk.run("sh", "-c", "exit 3", status: 78) }] }

    it { expect { journey.call }.to raise_error(failure, /exited 3, not 78/) }
  end

  context "when a command fails that should not" do
    let(:steps) { [step { desk.run("sh", "-c", "exit 3") }] }

    it { expect { journey.call }.to raise_error(failure, /exited 3, not 0/) }
  end

  context "when a step loses a file its user made, and says nothing" do
    let(:steps) do
      [step do
        laptop.keep("mine.md", "mine")
        File.delete(laptop.path("mine.md"))
      end]
    end

    it { expect { journey.call }.to raise_error(failure, /a step: .*: laptop: mine\.md is gone/) }
  end

  describe ".steps" do
    subject(:names) { described_class::STEPS }

    it "names every file in integration/steps once" do
      expect(names).to match_array(Dir.children(File.expand_path("../../integration/steps", __dir__)).map { File.basename(it, ".rb") })
    end

    it { expect(described_class.steps.map(&:title)).to all(match(/\S/)) }
  end
end
