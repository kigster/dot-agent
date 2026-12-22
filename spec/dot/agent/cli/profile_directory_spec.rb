# frozen_string_literal: true

require "shellwords"
require "tmpdir"

# An address given where a directory belongs: made into a path, it was printed
# with its password, since `https:/u:pw@host` no longer reads as a URL.
RSpec.describe "a profile directory given as an address", type: :aruba do
  subject(:command) { last_command_started }

  let(:home) { expand_path("home") }

  before do
    FileUtils.mkdir_p(home)
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "DOT_AGENT_ROOT" => expand_path("work"),
      "AGENTS_DIR" => File.join(home, ".agents"), "CLAUDE_DIR" => File.join(home, ".claude"), "CODEX_HOME" => File.join(home, ".codex") }
      .each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop(["dota", *words].shelljoin, fail_on_error: false)
  end

  shared_examples "a refusal that shows no secret" do
    it "exits 64, says what is wanted, and writes nothing", :aggregate_failures do
      expect(command).to have_exit_status(64)
      expect(command.stderr).to include("names a directory on this machine, and this reads as an address")
      expect(command.stdout + command.stderr).not_to include("s3cret")
      expect(Dir.children(home)).to be_empty
    end
  end

  [%w[list], %w[install -n], %w[refresh -n], %w[agents], %w[executables], %w[configure -y], %w[configure --edit -n], %w[config validate],
   %w[local commit], %w[local push], %w[local pull], ["local", "clone", "git@git.example.com:alan/profile.git", "-n"], %w[local generate NAME -n]].each do |line|
    describe "dota #{line.join(" ")} --profile URL" do
      let(:words) { [*line, "--profile", "https://alan:s3cret@git.example.com/profile"] }

      it_behaves_like "a refusal that shows no secret"
    end
  end

  ["https://alan:s3cret@git.example.com/profile", "https:/alan:s3cret@git.example.com/profile", "https://s3cret@git.example.com/profile", "https//s3cret@git.example.com/profile",
   "alan:s3cret@git.example.com:profile", "alan:s3cret@git.example.com/profile", "https://git.example.com/profile", "file:///srv/profile"].each do |address|
    describe "dota local generate NAME #{address} -n" do
      let(:words) { ["local", "generate", "my-profile", address, "-n"] }

      it_behaves_like "a refusal that shows no secret"
    end
  end

  # What a path may hold, without being taken for an address.
  ["/tmp/alan:x@home", "./alan:x@home", "~/alan@home", "profile@2", "a:b", "my profile"].each do |path|
    describe "dota list --profile '#{path}'" do
      let(:words) { ["list", "--profile", path] }

      it { is_expected.to have_exit_status(78) }
      it { expect(command.stderr).to include("no profile at") }
    end
  end
end
