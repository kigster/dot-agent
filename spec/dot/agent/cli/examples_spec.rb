# frozen_string_literal: true

RSpec.describe Dot::Agent::CLI::Examples, type: :aruba do
  subject(:command) { last_command_started }

  before { run_command_and_stop("dota examples") }

  it { is_expected.to have_exit_status(0) }
  it { is_expected.to have_output(/^sources:/) }
end
