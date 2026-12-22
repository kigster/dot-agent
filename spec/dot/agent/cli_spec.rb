# frozen_string_literal: true

RSpec.describe Dot::Agent::CLI, type: :aruba do
  subject(:command) { last_command_started }

  before { run_command_and_stop(argv, fail_on_error: false) }

  describe "with no arguments" do
    let(:argv) { "dota" }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output(/COMMANDS/) }
    it { is_expected.to have_output(/^dota$/) }
  end

  describe "help" do
    let(:argv) { "dota --help" }

    it { is_expected.to have_exit_status(0) }

    %w[concept local install refresh list agents executables configure examples version completion].each do |name|
      it("lists #{name}") { is_expected.to have_output(/^\s+#{name}\s{2,}\S/) }
    end

    it("lists config, with validate only") { is_expected.to have_output(/^\s+config\s+Subcommands: validate$/) }
  end

  describe "the help's groups" do
    subject(:layout) { command.stdout.scan(/^[A-Z][A-Z ]+$|^  [a-z]+(?=\s{2,}\S)/).map(&:strip) }

    let(:argv) { "dota --help" }
    let(:expected) do
      ["USAGE", "COMMANDS", "concept", "YOUR PRIVATE PROFILE", "local",
       "MANAGE AGENTIC ENVIRONMENT", "install", "refresh", "list", "agents", "executables", "hooks",
       "CONFIGURATION", "configure", "config", "examples", "OTHER", "version", "completion", "OPTIONS"]
    end

    it { is_expected.to eq(expected) }
  end

  ["generate my-dot-agent-config", "checkout git@example.com:alan/profile.git"].each do |old|
    describe "`#{old}`, which `local` replaced" do
      let(:argv) { "dota #{old}" }

      it { is_expected.to have_exit_status(1) }
    end
  end

  describe "version" do
    let(:argv) { "dota version" }

    it { is_expected.to have_output(/#{Regexp.escape(Dot::Agent::VERSION)}/) }
  end

  describe "an unknown command" do
    let(:argv) { "dota frobnicate" }

    it { is_expected.not_to have_exit_status(0) }
  end

  %w[bash zsh].each do |shell|
    describe "completion #{shell}" do
      let(:argv) { "dota completion #{shell}" }

      it { is_expected.to have_exit_status(0) }
      it { is_expected.to have_output(/dota/) }
      it { is_expected.to have_output(/generate/) }
    end
  end
end
