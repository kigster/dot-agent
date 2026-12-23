# frozen_string_literal: true

require "tmpdir"
require_relative "../../support/editor_scripts"

RSpec.describe Dot::Agent::Configure do
  include EditorScripts

  subject(:edit) do
    described_class.edit(paths:, reporter: Dot::Agent::Reporter.new(err: stderr, color: false), env:,
                         with: "vim", installer_check:)
  end

  let(:root) { Dir.mktmpdir("configure-") }
  let(:scripts_dir) { File.join(root, "editors") }
  let(:paths) { Dot::Agent::Paths.default(env: { "XDG_CONFIG_HOME" => File.join(root, "xdg") }, home: root) }
  let(:env) { { "PATH" => scripts_dir } }
  let(:stderr) { StringIO.new }
  let(:replacement) { nil }
  let(:installer_check) { nil }

  before do
    FileUtils.mkdir_p(File.dirname(paths.config_file))
    File.write(paths.config_file, "sources: []\n")
    install_editor("vim", replacement:)
  end

  after { FileUtils.remove_entry(root) }

  describe "when there is no configuration" do
    before { FileUtils.rm(paths.config_file) }

    it { expect { edit }.to raise_error(Dot::Agent::ConfigError, /no configuration at.*`dota configure` without --edit.*dota local clone REPO/) }
    it { expect(arguments_of("vim")).to be_nil }
  end

  describe ".editor_names" do
    it { expect(described_class.editor_names).to eq(%w[vscode cursor vim emacs jetbrains]) }
  end

  describe ".flows" do
    it { expect(described_class.flows).to eq(%w[ruby python javascript rust go cpp claude-code codex gemini-neon minimal curated manual]) }
  end

  describe "the editor that runs" do
    let(:other_dir) { File.join(root, "elsewhere") }
    let(:env) { { "PATH" => ":#{scripts_dir}" } }

    # An empty PATH entry means the current directory to the operating
    # system. The program that was found, not a bare name, is what runs.
    it "is the one found, never a program of the same name in the current directory" do
      FileUtils.mkdir_p(other_dir)
      File.write(File.join(other_dir, "vim"), "#!/bin/sh\nexit 9\n")
      FileUtils.chmod(0o755, File.join(other_dir, "vim"))
      Dir.chdir(other_dir) { edit }
      expect(arguments_of("vim")).to eq([paths.config_file])
    end
  end

  describe "the installer's check" do
    describe "when none is given" do
      it { expect { edit }.not_to raise_error }
    end

    describe "when it accepts the file" do
      let(:installer_check) { instance_double(Proc, call: nil) }

      before { edit }

      it { expect(installer_check).to have_received(:call).with(paths.config_file) }
      it { expect(stderr.string).to include("is valid") }
    end

    describe "when it refuses the file" do
      let(:installer_check) { ->(_file) { raise Dot::Agent::ConfigError, "source 'x' needs a repo" } }

      it { expect { edit }.to raise_error(Dot::Agent::ConfigError, /needs a repo/) }

      it "reports the verdict and keeps the file" do
        expect { edit }.to raise_error(Dot::Agent::ConfigError)
        expect(stderr.string).to include("stays as you edited it")
      end
    end

    describe "when it fails in some other way" do
      let(:installer_check) { ->(_file) { raise KeyError, "missing key" } }

      it { expect { edit }.to raise_error(KeyError, "missing key") }

      it "still reports a verdict" do
        expect { edit }.to raise_error(KeyError)
        expect(stderr.string).to include("could not be validated (KeyError)", "stays as you edited it")
      end
    end

    describe "when the schema refuses the file first" do
      let(:replacement) { "sources: 5\n" }
      let(:installer_check) { instance_double(Proc, call: nil) }

      it "never reaches the installer's check" do
        expect { edit }.to raise_error(Dot::Agent::ConfigError, /breaks the schema/)
        expect(installer_check).not_to have_received(:call)
      end
    end
  end
end
