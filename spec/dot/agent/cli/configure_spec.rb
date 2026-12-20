# frozen_string_literal: true

require_relative "../../../support/editor_scripts"

RSpec.describe Dot::Agent::CLI::Configure, type: :aruba do
  include EditorScripts

  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }
  let(:scripts_dir) { expand_path("editors") }
  let(:config_file) { File.join(home, ".config", "dot-agent", "profile", "config", "configuration.yml") }
  let(:valid_config) { "sources: []\n" }
  let(:invalid_config) { "sources: 5\n" }
  let(:profile_config) { valid_config }
  let(:installed) { %w[code cursor vim emacs rubymine idea webstorm pycharm] }
  let(:visual) { "" }
  let(:editor) { "" }
  let(:flags) { "" }
  let(:replacement) { nil }
  let(:status) { 0 }

  before do
    install_profile(home, profile_config) if profile_config
    installed.each { install_editor(it, replacement:, status:) }
    FileUtils.mkdir_p(scripts_dir)
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "PATH" => scripts_dir,
      "VISUAL" => visual, "EDITOR" => editor }.each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota configure #{flags}", fail_on_error: false)
  end

  {
    "vscode" => %w[code --wait],
    "cursor" => %w[cursor --wait],
    "vim" => %w[vim],
    "emacs" => %w[emacs]
  }.each do |name, program_and_flags|
    describe "--with #{name}" do
      let(:flags) { "--with #{name}" }

      it { is_expected.to have_exit_status(0) }
      it { expect(command.stdout).to eq("") }
      it { expect(arguments_of(program_and_flags.first)).to eq([*program_and_flags.drop(1), config_file]) }
      it { expect(command.stderr).to include("#{config_file} is valid") }
    end
  end

  describe "--with jetbrains" do
    let(:flags) { "--with jetbrains" }

    describe "when several are installed" do
      it { expect(arguments_of("rubymine")).to eq(["--wait", config_file]) }
      it { expect(arguments_of("idea")).to be_nil }
    end

    describe "when only a later one is installed" do
      let(:installed) { %w[webstorm pycharm] }

      it { expect(arguments_of("webstorm")).to eq(["--wait", config_file]) }
      it { expect(arguments_of("pycharm")).to be_nil }
    end

    describe "when none is installed" do
      let(:installed) { [] }

      it { is_expected.to have_exit_status(64) }
      it { expect(command.stderr).to include("rubymine", "idea", "webstorm", "pycharm", "Command-line Launcher") }
    end
  end

  describe "--with for a desktop editor that is not installed" do
    let(:flags) { "--with vscode" }
    let(:installed) { %w[vim] }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("`code` is not on PATH", "Shell Command: Install 'code'") }
  end

  describe "--with for a terminal editor that is not installed" do
    let(:flags) { "--with emacs" }
    let(:installed) { [] }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("`emacs` is not on PATH") }
    it { expect(command.stderr).not_to include("Install") }
  end

  describe "--with an unknown editor" do
    let(:flags) { "--with nano" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include('"nano"', "vscode, cursor, vim, emacs, jetbrains") }
    it { expect(arguments_of("vim")).to be_nil }
  end

  describe "without --with" do
    describe "when $VISUAL and $EDITOR are both set" do
      let(:visual) { "vim" }
      let(:editor) { "emacs" }

      it { expect(arguments_of("vim")).to eq([config_file]) }
      it { expect(arguments_of("emacs")).to be_nil }
    end

    describe "when only $EDITOR is set, with an argument" do
      let(:editor) { "code --wait" }

      it { expect(arguments_of("code")).to eq(["--wait", config_file]) }
    end

    describe "when $VISUAL is blank" do
      let(:visual) { "   " }
      let(:editor) { "emacs" }

      it { expect(arguments_of("emacs")).to eq([config_file]) }
    end

    describe "when neither is set" do
      it { is_expected.to have_exit_status(64) }
      it { expect(command.stderr).to include("set $VISUAL or $EDITOR, or pass --with") }
    end

    describe "when the value has an unbalanced quote" do
      let(:editor) { "vim 'oops" }

      it { is_expected.to have_exit_status(64) }
      it { expect(command.stderr).to include("cannot read the editor command") }
    end

    describe "when the program is not installed" do
      let(:editor) { "nonexistent-editor" }

      it { is_expected.to have_exit_status(64) }
      it { expect(command.stderr).to include("cannot run nonexistent-editor") }
    end
  end

  describe "when there is no profile" do
    let(:profile_config) { nil }
    let(:flags) { "--with vim" }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("no configuration at", "dota checkout REPO", "dota generate NAME") }
    it { expect(arguments_of("vim")).to be_nil }
  end

  describe "--profile DIR" do
    let(:other_profile) { expand_path("elsewhere") }
    let(:flags) { "--with vim --profile #{other_profile}" }

    before do
      FileUtils.mkdir_p(File.join(other_profile, "config"))
      File.write(File.join(other_profile, "config", "configuration.yml"), valid_config)
      run_command_and_stop("dota configure #{flags}", fail_on_error: false)
    end

    it { expect(arguments_of("vim")).to eq([File.join(other_profile, "config", "configuration.yml")]) }
  end

  describe "when the edit makes the file invalid" do
    let(:flags) { "--with vim" }
    let(:replacement) { invalid_config }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("breaks the schema", "stays as you edited it") }
    it { expect(File.read(config_file)).to eq(invalid_config) }
  end

  describe "when the edit leaves a valid file" do
    let(:flags) { "--with vim" }
    let(:replacement) { "sources: []\nagents: []\n" }

    it { is_expected.to have_exit_status(0) }
    it { expect(File.read(config_file)).to eq(replacement) }
  end

  describe "when the editor exits with an error" do
    let(:flags) { "--with vim" }
    let(:replacement) { invalid_config }
    let(:status) { 3 }

    it { is_expected.to have_exit_status(1) }
    it { expect(command.stderr).to include("vim exited with status 3", "not validated") }
    it { expect(command.stderr).not_to include("breaks the schema") }
  end

  describe "-n" do
    let(:flags) { "--with vscode -n" }
    let(:replacement) { invalid_config }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stdout).to eq("") }
    it { expect(command.stderr).to include("would run: code --wait #{config_file}") }
    it { expect(arguments_of("code")).to be_nil }
    it { expect(File.read(config_file)).to eq(valid_config) }
  end

  describe "--dry-run with $EDITOR" do
    let(:flags) { "--dry-run" }
    let(:editor) { "vim -u NONE" }

    it { expect(command.stderr).to include("would run: vim -u NONE #{config_file}") }
    it { expect(arguments_of("vim")).to be_nil }
  end

  describe "--dry-run for an editor that is not installed" do
    let(:flags) { "--with cursor --dry-run" }
    let(:installed) { [] }

    it { is_expected.to have_exit_status(64) }
  end
end
