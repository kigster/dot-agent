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

  describe "#open when the opener fails" do
    before { programs.open(file) }

    it("can say which file to open by hand") { expect(runner.consequences).to eq(["open #{file} yourself"]) }
  end

  describe "#page" do
    subject(:page) { programs.page("\e[36mwords\e[0m\n") }

    it "gives less a file holding the text, and asks it to keep colours" do
      page
      expect(runner.commands).to match([["less", "-R", String]])
      expect(runner.contents).to eq(["\e[36mwords\e[0m\n"])
    end

    it "removes the file once less has exited" do
      page
      expect(File).not_to exist(runner.commands.first.last)
    end

    describe "when less fails" do
      let(:runner) { RecordingRunner.new(error: Dot::Agent::Error.new("less exited with status 2")) }

      it "passes the error on, and removes the file" do
        expect { page }.to raise_error(Dot::Agent::Error, /status 2/)
        expect(File).not_to exist(runner.commands.first.last)
      end
    end
  end

  # The default runner, with a program that cannot exist.
  describe "a program that is not installed" do
    subject(:programs) { described_class.new(host_os:) }

    around do |example|
      saved = ENV.fetch("PATH")
      ENV["PATH"] = directory
      example.run
    ensure
      ENV["PATH"] = saved
    end

    it { expect { programs.open(file) }.to raise_error(Dot::Agent::Error, /cannot run "open": .*open #{Regexp.escape(file)} yourself/) }
    it { expect { programs.page("text") }.to raise_error(Dot::Agent::Error, /cannot run "less": .*drop --less/) }
  end
end
