# frozen_string_literal: true

require "tmpdir"
require_relative "../../../support/recording_runner"

RSpec.describe Dot::Agent::Concept::Programs do
  subject(:programs) { described_class.new(runner:, host_os:) }

  let(:runner) { RecordingRunner.new }
  let(:host_os) { "darwin25" }
  let(:directory) { Dir.mktmpdir("programs-") }
  let(:file) { File.join(directory, "it's a; file.md").tap { File.write(it, "text") } }

  after { FileUtils.remove_entry(directory) }

  describe "#open" do
    before { programs.open(file) }

    it("uses open on macOS") { expect(runner.commands).to eq([["open", file]]) }

    describe "on Linux" do
      let(:host_os) { "linux-gnu" }

      it { expect(runner.commands).to eq([["xdg-open", file]]) }
    end
  end

  describe "#open on a system with no known opener" do
    let(:host_os) { "mswin" }

    it { expect { programs.open(file) }.to raise_error(Dot::Agent::Error, /mswin.*#{Regexp.escape(file)}/) }
  end

  describe "#open when the opener is missing or fails" do
    let(:runner) { RecordingRunner.new(succeed: false) }

    it { expect { programs.open(file) }.to raise_error(Dot::Agent::Error, /`open`.*#{Regexp.escape(file)}/) }
  end

  describe "#page" do
    let(:page) { programs.page("\e[36mwords\e[0m\n") }

    it "gives less a file holding the text, and asks it to keep colours" do
      page
      expect(runner.commands).to match([["less", "-R", String]])
      expect(runner.contents).to eq(["\e[36mwords\e[0m\n"])
    end

    it "removes the file once less has exited" do
      page
      expect(File).not_to exist(runner.commands.first.last)
    end

    describe "when less is missing or fails" do
      let(:runner) { RecordingRunner.new(succeed: false) }

      it { expect { page }.to raise_error(Dot::Agent::Error, /`less`/) }
    end

    # In less, Ctrl-C belongs to less: the terminal sends it to dota as well.
    describe "when Ctrl-C is pressed in less" do
      let(:runner) { RecordingRunner.new(during: -> { Process.kill("INT", Process.pid) && sleep(0.05) }) }

      it { expect { page }.not_to raise_error }

      it "puts the previous handler back" do
        before_handler = Signal.trap("INT", "DEFAULT")
        page
        expect(Signal.trap("INT", before_handler)).to eq("DEFAULT")
      end
    end
  end
end
