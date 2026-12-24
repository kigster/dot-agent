# frozen_string_literal: true

require_relative "../../../../support/github_addresses"

# Whose repository a bare NAME is.
RSpec.describe Dot::Agent::CLI::Local::Generate, "#owner", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with github.com on this disk"

  let(:arguments) { "my-dot-agent-config" }
  let(:switches) { [] }
  let(:settings) { {} }
  let(:git_extra_config) { settings.map { |key, value| "[#{key.split(".").first}]\n\t#{key.split(".").last} = #{value}\n" }.join }
  let(:stderr) { command.stderr }
  let(:gh_calls) { FakeGh.calls(state) }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    set_environment_variable("USER", "alan")
    switches.each { |marker| FileUtils.touch(File.join(state, marker)) }
    run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
  end

  { "github.user" => { "github.user" => "grace-hopper", "user.username" => "ada-lovelace" },
    "user.username" => { "user.username" => "grace-hopper" } }.each do |key, configured|
    describe "with #{key} in git's configuration" do
      let(:settings) { configured }

      it "does not ask gh", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(gh_calls).to include("repo create github.com/grace-hopper/my-dot-agent-config --private")
        expect(gh_calls.grep(/api user/)).to be_empty
        expect(stderr).to include("created by dota", "published the profile to git@github.com:grace-hopper/my-dot-agent-config.git (private)")
        expect(HermeticGit.git(profile, "config", "remote.origin.url").strip).to eq("git@github.com:grace-hopper/my-dot-agent-config.git")
      end

      describe "and no REPO" do
        let(:arguments) { "" }

        it { expect(gh_calls).to include("repo create github.com/grace-hopper/dot-agent-alan --private") }
      end

      describe "and --dry-run" do
        let(:arguments) { "my-dot-agent-config -n" }

        it { expect(stderr).to include("push it to git@github.com:grace-hopper/my-dot-agent-config.git") }
        it { expect(gh_calls).to be_empty }
      end
    end
  end

  # user.name and user.email are set, and say nothing about GitHub.
  { "my-dot-agent-config" => "my-dot-agent-config", "" => "dot-agent-alan", "my-dot-agent-config -n" => "my-dot-agent-config" }.each do |typed, name|
    { "gh is signed out" => [["signed-out"], {}, "gh auth login"],
      "git's setting is no username" => [[], { "github.user" => "Grace Hopper" }, "`git config github.user` is \"Grace Hopper\", which is no GitHub username"] }.each do |why, (markers, configured, cause)|
      describe "with #{typed.inspect}, when #{why}" do
        let(:arguments) { typed }
        let(:switches) { markers }
        let(:settings) { configured }

        it "exits 64, says 'cannot tell your GitHub username'", :aggregate_failures do
          expect(command).to have_exit_status(64)
          expect(stderr).to include("cannot tell your GitHub username", cause, "name the repository as USER/REPO: `dota local generate USER/#{name}`", "`git config --global github.user USER`")
          expect(File).not_to exist(File.join(home, ".config"))
          expect(gh_calls.grep(/create/)).to be_empty
        end
      end
    end
  end

  %w[alan-turing/config git@github.com:alan-turing/config].each do |typed|
    describe "with #{typed}, which says it" do
      let(:arguments) { typed }
      let(:settings) { { "github.user" => "Grace Hopper" } }

      it "exits 0, checks the gh calls", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(gh_calls.grep(/api user/)).to be_empty
      end
    end
  end
end
