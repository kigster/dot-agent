# frozen_string_literal: true

require_relative "../../../support/editor_scripts"

# `configure --edit`: the editor, then the validation. The walk is in
# configure_walk_spec.rb.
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
  let(:signal) { nil }
  # Anything a group needs done to the home after it is set up and before the command runs.
  let(:prepare) { nil }

  before do
    install_profile(home, profile_config) if profile_config
    installed.each { install_editor(it, replacement:, status:, signal:) }
    FileUtils.mkdir_p(scripts_dir)
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "PATH" => scripts_dir,
      "VISUAL" => visual, "EDITOR" => editor }.each { |name, value| set_environment_variable(name, value) }
    prepare
    run_command_and_stop("dota configure --edit #{flags}", fail_on_error: false)
  end

  {
    "vscode" => %w[code --wait],
    "cursor" => %w[cursor --wait],
    "vim" => %w[vim],
    "emacs" => %w[emacs]
  }.each do |name, program_and_flags|
    describe "--with #{name}" do
      let(:flags) { "--with #{name}" }

      it "exits 0, checks the arguments", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(command.stdout).to eq("")
        expect(arguments_of(program_and_flags.first)).to eq([*program_and_flags.drop(1), config_file])
        expect(command.stderr).to include("#{config_file} is valid")
      end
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
      it { expect(command.stdout).to eq("") }
      it { expect(command.stderr).to include("rubymine", "idea", "webstorm", "pycharm", "Command-line Launcher") }
    end
  end

  describe "--with for a desktop editor that is not installed" do
    let(:flags) { "--with vscode" }
    let(:installed) { %w[vim] }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stdout).to eq("") }
    it { expect(command.stderr).to include("`code` is not on PATH", "Shell Command: Install 'code'") }
  end

  describe "--with for a terminal editor that is not installed" do
    let(:flags) { "--with emacs" }
    let(:installed) { [] }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stdout).to eq("") }
    it { expect(command.stderr).to include("`emacs` is not on PATH") }
    it { expect(command.stderr).not_to include("Install") }
  end

  describe "--with an unknown editor" do
    let(:flags) { "--with nano" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stdout).to eq("") }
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
      it { expect(command.stdout).to eq("") }
      it { expect(command.stderr).to include("set $VISUAL or $EDITOR, or pass --with") }
    end

    describe "when the value has an unbalanced quote" do
      let(:editor) { "vim 'oops" }

      it { is_expected.to have_exit_status(64) }
      it { expect(command.stdout).to eq("") }
      it { expect(command.stderr).to include("cannot read $EDITOR") }
    end

    describe "when the program is not installed" do
      let(:editor) { "nonexistent-editor" }

      it { is_expected.to have_exit_status(64) }
      it { expect(command.stdout).to eq("") }
      it { expect(command.stderr).to include("$EDITOR names \"nonexistent-editor\"", "not an executable on PATH") }
    end
  end

  describe "--profile DIR" do
    let(:other_profile) { expand_path("elsewhere") }
    let(:flags) { "--with vim --profile #{other_profile}" }

    let(:prepare) do
      FileUtils.mkdir_p(File.join(other_profile, "config"))
      File.write(File.join(other_profile, ".dot-agent.yml"), "schema_version: 1\ntype: personal-profile\n")
      File.write(File.join(other_profile, "config", "configuration.yml"), valid_config)
    end

    it { expect(arguments_of("vim")).to eq([File.join(other_profile, "config", "configuration.yml")]) }
  end

  describe "when the profile exists without a configuration" do
    let(:flags) { "--with vim" }

    let(:prepare) { FileUtils.rm(config_file) }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stderr).to include("no configuration at ~/.config/dot-agent/profile/config/configuration.yml", "run `dota configure`") }
    it { expect(command.stdout).to eq("") }
    it { expect(arguments_of("vim")).to be_nil }
  end

  describe "when there is no profile at all" do
    let(:profile_config) { nil }
    let(:flags) { "--with vim" }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stdout).to eq("") }
    it { expect(command.stderr).to include("no profile at ~/.config/dot-agent/profile", "dota local generate") }
    it { expect(arguments_of("vim")).to be_nil }
  end

  describe "when the directory is not marked as a profile" do
    let(:flags) { "--with vim" }
    let(:prepare) { FileUtils.rm(File.join(home, ".config", "dot-agent", "profile", ".dot-agent.yml")) }

    it { is_expected.to have_exit_status(78) }
    it { expect(command.stdout).to eq("") }
    it { expect(command.stderr).to include("is not a dot-agent profile", ".dot-agent.yml") }
    it { expect(arguments_of("vim")).to be_nil }
  end

  describe "when the edit leaves a filter that is no regular expression" do
    let(:flags) { "--with vim" }
    let(:replacement) do
      "sources:\n  - name: bad\n    type: skills\n    repo: git@example.com:x.git\n    include_skills: \"/(unclosed/\"\n"
    end

    it "exits 78, says 'not a valid regular expression'", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(command.stdout).to eq("")
      expect(command.stderr).to include("not a valid regular expression", "stays as you edited it")
      expect(File.read(config_file)).to eq(replacement)
    end
  end

  describe "when the edit leaves a YAML syntax error" do
    let(:flags) { "--with vim" }
    let(:replacement) { "sources: [unclosed\n" }

    it "exits 78, says 'is not valid YAML'", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(command.stderr).to include("is not valid YAML", "stays as you edited it")
      expect(command.stdout).to eq("")
      expect(File.read(config_file)).to eq(replacement)
    end
  end

  describe "when the editor is interrupted" do
    let(:flags) { "--with vim" }
    let(:signal) { "INT" }

    it "exits 130, says 'interrupted while vim was open'", :aggregate_failures do
      expect(command).to have_exit_status(130)
      expect(command.stderr).to include("interrupted while vim was open", "not validated")
      expect(command.stdout).to eq("")
    end
  end

  describe "when the edit makes the file invalid" do
    let(:flags) { "--with vim" }
    let(:replacement) { invalid_config }

    it "exits 78, says 'breaks the schema'", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(command.stdout).to eq("")
      expect(command.stderr).to include("breaks the schema", "stays as you edited it")
      expect(File.read(config_file)).to eq(invalid_config)
    end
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

    it "exits 1, says 'vim exited with status 3'", :aggregate_failures do
      expect(command).to have_exit_status(1)
      expect(command.stdout).to eq("")
      expect(command.stderr).to include("vim exited with status 3", "not validated")
      expect(command.stderr).not_to include("breaks the schema")
    end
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
    it { expect(command.stdout).to eq("") }
  end

  describe "--edit with a flag of the walk" do
    let(:flags) { "--flow curated" }

    it { is_expected.to have_exit_status(64) }
    it { expect(command.stderr).to include("--edit asks nothing") }
  end
end
