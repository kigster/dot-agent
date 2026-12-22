# frozen_string_literal: true

RSpec.describe Dot::Agent::CLI::Local, type: :aruba do
  subject(:command) { last_command_started }

  before { run_command_and_stop("dota local #{arguments}".strip, fail_on_error: false) }

  describe "with no subcommand" do
    let(:arguments) { "" }

    it { is_expected.to have_exit_status(0) }
    it { expect(command.stdout.scan(/^  ([a-z]+)\s{2,}\S/).flatten).to eq(%w[generate commit push pull clone gather purge remove]) }
    it("names the aliases") { is_expected.to have_output(/local c +commit/) }
  end

  describe "with an unknown subcommand" do
    let(:arguments) { "frobnicate" }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output(/no subcommand "frobnicate" in `dota local`; use generate, commit, push, pull, clone, gather, purge or remove/) }
  end

  describe "with an address and no `clone` in front of it" do
    let(:arguments) { "https:/alan:s3cret@example.com/x" }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output(%r{no subcommand "\*\*\*@example\.com/x"}) }
  end

  { "g" => "generate", "c" => "commit", "p" => "push", "l" => "clone", "r" => "remove" }.each do |short, long|
    describe "the alias #{short}" do
      let(:arguments) { "#{short} --help" }

      it { is_expected.to have_exit_status(0) }
      it { expect(Dot::Agent::CLI.get(["local", short]).command).to eq(Dot::Agent::CLI.get(["local", long]).command) }
    end
  end
end
