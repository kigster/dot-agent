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

    %w[generate examples configure version completion].each do |name|
      it("lists #{name}") { is_expected.to have_output(/^\s+#{name}\s{2,}\S/) }
    end

    it("lists config, with validate only") { is_expected.to have_output(/^\s+config\s+Subcommands: validate$/) }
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
