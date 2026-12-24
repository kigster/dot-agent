# frozen_string_literal: true

require "asciidoctor-pdf"
require "tmpdir"
require_relative "../../../support/fake_terminal"
require_relative "../../../support/recording_runner"

# Through the facade: what matters is what `explain` leaves on disk or on STDOUT.
RSpec.describe Dot::Agent::Concept::Destination do
  subject(:explain) do
    Dot::Agent::Concept.explain(paths:, out:, reporter:, formats:, env: {}, columns:, programs:, scratch:, output:, overwrite:)
  end

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:formats) { [] }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:err) { StringIO.new }
  let(:runner) { RecordingRunner.new }
  let(:programs) { Dot::Agent::Concept::Programs.new(runner:, host_os: "darwin25") }
  let(:scratch) { Dir.mktmpdir("concept-") }
  let(:columns) { 120 }
  let(:out) { Dot::Agent::MaskedStream.new(stream) }
  let(:stream) { StringIO.new }
  let(:folder) { Dir.mktmpdir("saved-") }
  let(:output) { File.join(folder, "dota.out") }
  let(:overwrite) { false }
  let(:saved) { File.binread(output) }

  after { [folder, scratch].each { FileUtils.remove_entry(it) } }

  { markdown: "# ", pdf: "%PDF-", text: "" }.each do |format, start|
    describe "as #{format}" do
      let(:formats) { [format] }

      before { explain }

      it "opens nothing, names the file on STDERR, prints nothing on STDOUT", :aggregate_failures do
        expect(saved).to start_with(start)
        expect(runner.commands).to be_empty
        expect(err.string).to include("wrote #{output}")
        expect(stream.string).to be_empty
        # leaves nothing beside it, or in the temporary directory
        expect(Dir.children(folder) + Dir.children(scratch)).to eq(["dota.out"])
      end
    end
  end

  describe "with no format, from a coloured, narrow terminal" do
    let(:stream) { FakeTerminal.new }
    let(:columns) { 40 }

    before { explain }

    it { expect(saved).not_to include("\e") }
    it("is as wide as text gets, whatever the terminal") { expect(saved.dup.force_encoding("UTF-8").lines(chomp: true).map(&:length).max).to be_between(80, 95) }
    it("ends with one line break") { expect(saved).to match(/[^\n]\n\z/) }
  end

  describe "when the file exists" do
    let(:formats) { [:markdown] }

    before do
      File.write(output, "mine")
      File.chmod(0o600, output)
    end

    it "is refused, and stays as it was" do
      expect { explain }.to raise_error(Dot::Agent::Error, /#{Regexp.escape(output)} exists.*--overwrite/)
      expect(saved).to eq("mine")
    end

    describe "and --overwrite is given" do
      let(:overwrite) { true }

      before { explain }

      it { expect(saved).to start_with("# ") }
      it("keeps its permissions") { expect(File.stat(output).mode & 0o777).to eq(0o600) }
    end
  end

  describe "when a file appears during the conversion" do
    let(:formats) { [:pdf] }

    before do
      allow(Asciidoctor).to receive(:convert_file).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap { File.write(output, "mine") }
      end
    end

    it "is refused, and stays as it was" do
      expect { explain }.to raise_error(Dot::Agent::Error, /exists/)
      expect(saved).to eq("mine")
    end
  end

  describe "through a link, with --overwrite" do
    let(:formats) { [:markdown] }
    let(:overwrite) { true }
    let(:target) { File.join(folder, "target.md") }

    before do
      File.write(target, "old")
      File.symlink("target.md", output)
      explain
    end

    it("keeps the link") { expect(File).to be_symlink(output) }
    it("writes what it points at") { expect(File.read(target)).to start_with("# ") }
  end

  describe "through a dangling link" do
    before { File.symlink("nowhere.md", output) }

    it { expect { explain }.to raise_error(Dot::Agent::Error, /exists/) }
  end

  [Interrupt, Errno::ENOSPC].each do |failure|
    describe "when #{failure} stops the conversion" do
      let(:formats) { [:pdf] }

      before do
        allow(Asciidoctor).to receive(:convert_file) do |*, to_file:, **|
          File.write(to_file, "%PDF-half")
          raise failure
        end
      end

      it "leaves nothing behind" do
        expect { explain }.to raise_error(failure)
        expect(Dir.children(folder) + Dir.children(scratch)).to be_empty
      end
    end
  end

  describe "in a directory that cannot be written" do
    before { File.chmod(0o500, folder) }

    it { expect { explain }.to raise_error(Dot::Agent::Error, /cannot write #{Regexp.escape(output)}: Permission denied/) }
  end

  { "missing/dota.pdf" => [Dot::Agent::Error, /no directory .*missing/],
    "." => [Dot::Agent::Error, /is a directory/],
    "new/" => [Dot::Agent::Error, /is a directory/] }.each do |name, (error, message)|
    describe "named #{name}" do
      let(:formats) { [:pdf] }
      let(:output) { "#{folder}/#{name}" }

      it "is refused before anything is converted" do
        allow(Asciidoctor).to receive(:convert_file)
        expect { explain }.to raise_error(error, message)
        expect(Asciidoctor).not_to have_received(:convert_file)
      end
    end
  end

  describe "that is a device" do
    let(:output) { File::NULL }
    let(:overwrite) { true }

    it { expect { explain }.to raise_error(Dot::Agent::Error, /not a regular file/) }
  end

  ["", " ", "--pdf", "-m"].each do |name|
    describe "named #{name.inspect}" do
      let(:output) { name }

      it { expect { explain }.to raise_error(Dot::Agent::UsageError, /-o needs a FILE/) }
    end
  end

  describe "with :less" do
    let(:formats) { [:less] }

    it { expect { explain }.to raise_error(Dot::Agent::UsageError, /--less.*-o/) }
  end

  describe "that is missing, with --overwrite" do
    let(:output) { nil }
    let(:overwrite) { true }

    it { expect { explain }.to raise_error(Dot::Agent::UsageError, /--overwrite.*-o FILE/) }
  end

  describe "that is -" do
    let(:output) { "-" }

    { text: "", markdown: "# ", pdf: "%PDF-" }.each do |format, start|
      describe "as #{format}" do
        let(:formats) { [format] }

        before { explain }

        it "says nothing else", :aggregate_failures do
          expect(stream.string).to start_with(start)
          expect(stream.string).to include(format == :pdf ? "%%EOF" : "dota install")
          expect(err.string).to be_empty
          expect(runner.commands).to be_empty
        end
      end
    end

    describe "as a PDF whose bytes look like the password of a URL" do
      let(:formats) { [:pdf] }

      before { allow(Asciidoctor).to receive(:convert_file) { |*, to_file:, **| File.binwrite(to_file, "%PDF-\xFFa//\x80x@ https://alan:s3cret@host/x".b) } }

      it("changes no byte") { expect { explain }.to change(stream, :string).to("%PDF-\xFFa//\x80x@ https://alan:s3cret@host/x".b) }
    end

    describe "in front of a terminal" do
      let(:stream) { FakeTerminal.new }
      let(:columns) { 40 }

      it "prints text without colour, as wide as the terminal takes" do
        explain
        expect(stream.string).not_to include("\e")
        expect(stream.string.dup.force_encoding("UTF-8").lines(chomp: true)).to include(start_with("dota builds the"))
      end
    end

    describe "in front of a terminal, as a PDF" do
      let(:stream) { FakeTerminal.new }
      let(:formats) { [:pdf] }

      it "is refused, and prints nothing" do
        expect { explain }.to raise_error(Dot::Agent::UsageError, /terminal.*-o FILE/)
        expect(stream.string).to be_empty
      end
    end
  end
end
