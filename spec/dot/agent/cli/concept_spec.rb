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
    let(:first_command) { command.stdout[/^COMMANDS\n(.*?)\n\n/m, 1] }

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

      it "exits 0, checks the arguments", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(arguments_of("less").first).to eq("-R")
      end
    end
  end

  { "--markdown" => ".md", "-m" => ".md", "--pdf" => ".pdf", "-p" => ".pdf" }.each do |flag, extension|
    describe "concept explain #{flag}" do
      let(:argv) { "concept explain #{flag}" }

      it "exits 0, checks what was opened", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(opened).to match([end_with(extension)])
        expect(File).to exist(opened.first)
      end
    end
  end

  describe "two output flags" do
    let(:argv) { "concept explain -m -p" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("--markdown and --pdf") }
    it { expect(opened).to be_nil }
  end

  { "--markdown -o saved.md" => ["saved.md", "# "], "-p --output saved.pdf" => ["saved.pdf", "%PDF-"], "-o saved.txt" => ["saved.txt", ""] }
    .each do |flags, (name, start)|
    describe "concept explain #{flags}" do
      let(:argv) { "concept explain #{flags}" }

      it "opens nothing", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(File.binread(expand_path(name))).to start_with(start)
        expect(opened).to be_nil
        expect(command.stdout).to be_empty
        expect(command.stderr).to include("wrote saved.")
      end
    end
  end

  describe "concept explain --pdf -o -" do
    let(:argv) { "concept explain --pdf -o -" }

    it "exits 0", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(command.stdout).to start_with("%PDF-")
      expect(command.stderr).to be_empty
    end
  end

  describe "an existing file" do
    let(:argv) { "concept explain -m -o programs/less" }

    it { is_expected.to have_exit_status(1) }
    it { expect(command.stderr).to include("--overwrite") }

    describe "with --overwrite" do
      let(:argv) { "concept explain -m -o programs/less --overwrite" }

      it { is_expected.to have_exit_status(0) }
      it { expect(File.read(expand_path("programs/less"))).to start_with("# ") }
    end
  end

  # dry-cli itself refuses an option without its value, with status 1.
  { "--less -o saved.txt" => 64, "-o --pdf" => 64, "--overwrite" => 64, "--pdf -o" => 1 }.each do |flags, status|
    describe "concept explain #{flags}" do
      let(:argv) { "concept explain #{flags}" }

      it { is_expected.to have_exit_status(status) }
      it { expect(command.stderr).not_to be_empty }
      it { expect(opened).to be_nil }
      it { expect(Dir.children(expand_path("."))).to contain_exactly("home", "programs", "scratch") }
    end
  end

  describe "concept explain --help" do
    let(:argv) { "concept explain --help" }

    it { is_expected.to have_output(/-o, --output=VALUE/) }
    it { is_expected.to have_output(/--\[no-\]overwrite/) }
  end

  describe "concept show" do
    let(:argv) { "concept show" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stdout).to include("SET UP A MACHINE", "dota local generate") }
    it { expect(command.stdout.lines(chomp: true).map(&:length).max).to be <= 95 }
    it { expect(command.stderr).to be_empty }
  end

  describe "concept mermaid" do
    let(:argv) { "concept mermaid" }

    it "prints nothing a pipe would take, says where the page is", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(opened).to match([end_with("dota-concept.html")])
      expect(File.read(opened.first)).to include("dota local generate")
      expect(command.stdout).to be_empty
      expect(command.stderr).to include(opened.first)
    end
  end

  ["concept sdlc", "concept lifecycle"].each do |line|
    describe line do
      let(:argv) { line }

      it "opens a page with every label, in the colours of the labels", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(opened).to match([end_with("dota-sdlc.html")])
        expect(File.read(opened.first)).to include("review-rejected", "human-should-merge-this", ".completed { --box: #00ff00; --text: #000000; }")
        expect(File.read(opened.first)).not_to include("or run dota concept show")
        expect(command.stdout).to be_empty
      end
    end
  end
end
