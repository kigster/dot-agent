# frozen_string_literal: true

require_relative "../../../support/editor_scripts"

RSpec.describe Dot::Agent::CLI::Concept, type: :aruba do
  include EditorScripts

  subject(:command) { last_command_started }

  let(:scripts_dir) { expand_path("programs") }
  let(:scratch) { expand_path("scratch") }
  let(:argv) { "" }

  # Fake viewers come first on PATH, so no example can start a real one.
  before do
    %w[open xdg-open less].each { install_editor(it) }
    FileUtils.mkdir_p([scratch, expand_path("home")])
    { "HOME" => expand_path("home"), "TMPDIR" => scratch,
      "PATH" => [scripts_dir, "/usr/bin", "/bin"].join(File::PATH_SEPARATOR) }.each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota #{argv}".strip, fail_on_error: false)
  end

  # @return [Array<String>, nil] what this system's opener was given
  def opened = arguments_of("open") || arguments_of("xdg-open")

  describe "in the help" do
    let(:argv) { "--help" }
    let(:first_command) { command.stdout[/^COMMANDS\n(.*?)\n  \w+ {2,}(?!explain)/m, 1] }

    it("comes first, with its description") { expect(first_command.squeeze(" ").strip).to eq("concept explain the 'dota' CLI concept visually") }
  end

  ["concept", "concept --help"].each do |line|
    describe line do
      let(:argv) { line }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(/^  explain\s{2,}\S/) }
      it { is_expected.to have_output(/^  show\s{2,}\S/) }
      it { is_expected.to have_output(/^  mermaid\s{2,}\S/) }
    end
  end

  describe "an unknown subcommand" do
    let(:argv) { "concept draw" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include('"draw"', "explain", "show", "mermaid") }
  end

  ["", " --text", " -t"].each do |flag|
    describe "concept explain#{flag}" do
      let(:argv) { "concept explain#{flag}" }

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stdout).to include('dota install') }
      it { expect(command.stdout).not_to include("\e[") }
      it { expect(command.stderr).to be_empty }
    end
  end

  %w[--less -l].each do |flag|
    describe "concept explain #{flag}" do
      let(:argv) { "concept explain #{flag}" }

      it { is_expected.to have_exit_status(0) }
      it { expect(arguments_of("less").first).to eq("-R") }
    end
  end

  { "--markdown" => ".md", "-m" => ".md", "--pdf" => ".pdf", "-p" => ".pdf" }.each do |flag, extension|
    describe "concept explain #{flag}" do
      let(:argv) { "concept explain #{flag}" }

      it { is_expected.to have_exit_status(0) }
      it { expect(opened).to match([end_with(extension)]) }
      it { expect(File).to exist(opened.first) }
    end
  end

  describe "two output flags" do
    let(:argv) { "concept explain -m -p" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("--markdown and --pdf") }
    it { expect(opened).to be_nil }
  end

  describe "concept show" do
    let(:argv) { "concept show" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stdout).to include("Set up a machine", "dota local generate") }
    it { expect(command.stdout.lines(chomp: true).map(&:length).max).to be <= 95 }
    it { expect(command.stderr).to be_empty }
  end

  describe "concept mermaid" do
    let(:argv) { "concept mermaid" }

    it { is_expected.to have_exit_status(0) }
    it { expect(opened).to match([end_with("dota-concept.html")]) }
    it { expect(File.read(opened.first)).to include("dota local generate") }
    it("prints nothing a pipe would take") { expect(command.stdout).to be_empty }
    it("says where the page is") { expect(command.stderr).to include(opened.first) }
  end
end
