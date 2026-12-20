# frozen_string_literal: true

RSpec.describe Dot::Agent::CLI::Version, type: :aruba do
  subject(:command) { last_command_started }

  before { run_command_and_stop(argv, fail_on_error: false) }

  describe "version" do
    let(:argv) { "dota version" }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output("#{Dot::Agent::VERSION}\n") }
  end

  describe "--version" do
    let(:argv) { "dota --version" }

    it { is_expected.to have_output("#{Dot::Agent::VERSION}\n") }
  end

  describe "-V" do
    let(:argv) { "dota -V" }

    it { is_expected.to have_output("#{Dot::Agent::VERSION}\n") }
  end
end
