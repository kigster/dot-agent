# frozen_string_literal: true

require_relative "../../../../support/github_addresses"

# `local generate` where the profile directory is not empty.
RSpec.describe Dot::Agent::CLI::Local::Generate, "#standing", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with github.com on this disk"

  let(:stderr) { command.stderr }
  let(:creations) { FakeGh.calls(state).grep(/create/) }
  let(:arguments) { address }
  # What the profile directory holds, and the origin it has; nil for none.
  let(:local_files) { { ".dot-agent.yml" => "type: personal-profile\n" } }
  let(:origin) { nil }
  # The files of the repository on GitHub; nil when there is none.
  let(:there) { nil }

  # @return [void]
  def make_profile
    local_files.each do |name, text|
      FileUtils.mkdir_p(File.dirname(File.join(profile, name)))
      File.write(File.join(profile, name), text)
    end
    ProfileRepository.git(profile, "init", "--quiet", "--initial-branch=main")
    ProfileRepository.git(profile, "add", "--all")
    ProfileRepository.git(profile, "commit", "--quiet", "-m", "My own work")
    ProfileRepository.git(profile, "remote", "add", "origin", origin) if origin
  end

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    if there
      on_github(there)
      FileUtils.touch(File.join(state, "exists"))
    end
    make_profile
    run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
  end

  # The profile a run left that could not push, and the same command again.
  [nil, "git@github.com:alan-turing/my-dot-agent-config", "https://github.com/alan-turing/my-dot-agent-config.git"].each do |wired|
    %w[git@github.com:alan-turing/my-dot-agent-config my-dot-agent-config].each do |typed|
      describe "with a profile whose origin is #{wired.inspect}, and no repository at #{typed}" do
        let(:origin) { wired }
        let(:arguments) { typed }

        it "publishes what is there and adds no commit, keeps the origin it had", :aggregate_failures do
          expect(command).to have_exit_status(0)
          expect(creations).to contain_exactly("repo create github.com/alan-turing/my-dot-agent-config --private")
          expect(stderr).to include("~/.config/dot-agent/profile is a profile already, so it is published as it is")
          expect(remote_subjects).to eq("My own work\n")
          expect(HermeticGit.git(profile, "config", "remote.origin.url").strip).to(wired ? eq(wired) : start_with("git@github.com:"))
        end
      end
    end
  end

  describe "with a profile in use, and a blank repository" do
    let(:local_files) { { ".dot-agent.yml" => "type: personal-profile\n", "config/configuration.yml" => "sources: []\n" } }
    let(:there) { {} }
    let(:arguments) { "#{address} -y" }

    it "exits 0, says 'next: dota install'", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(remote_subjects).to eq("My own work\n")
      expect(stderr.lines.last).to include("next: `dota install`")
    end
  end

  describe "with a profile, and a repository that holds something else" do
    let(:there) { { "README.md" => "Mine\n" } }
    let(:arguments) { "#{address} -y" }

    it "exits 78, checks the remote subjects", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(remote_subjects).to eq("Something else\n")
    end
  end

  describe "with a profile that has another origin" do
    let(:origin) { "git@github.com:alan-turing/older" }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("has another origin, git@github.com:alan-turing/older") }
    it { expect(FakeGh.calls(state)).to be_empty }
  end

  describe "with a profile without origin, and a repository that holds a profile" do
    let(:there) { { ".dot-agent.yml" => "type: personal-profile\n" } }
    let(:arguments) { "#{address} -y" }

    it "exits 78, says 'holds a profile with commits'", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(stderr).to include("holds a profile with commits that ~/.config/dot-agent/profile does not have, so yours is not published there. To use", "Nothing was changed")
      expect(HermeticGit.git(profile, "log", "--format=%s")).to eq("My own work\n")
    end
  end

  # Generated here, never pushed; generated again on another machine, and pushed.
  describe "with a profile, and an unrelated one in the repository its origin names" do
    let(:origin) { address }
    let(:there) { { ".dot-agent.yml" => "type: personal-profile\n" } }

    it "exits 78, says 'yours is not published there'", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(stderr).to include("yours is not published there. When it is this one with newer commits, run `dota local pull`")
      expect(stderr).not_to include("published to")
    end
  end

  describe "with a repository that is no profile" do
    let(:local_files) { { "notes.txt" => "Mine\n" } }
    let(:there) { {} }
    let(:arguments) { "#{address} -y" }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("already exists; generate never writes over it") }
    it("asks GitHub nothing") { expect(FakeGh.calls(state)).to be_empty }
    it { expect(HermeticGit.git(profile, "log", "--format=%s")).to eq("My own work\n") }
  end

  # GitHub takes either case for the same repository.
  describe "with a profile whose origin is written in another case" do
    let(:origin) { "https://github.com/Alan-Turing/My-Dot-Agent-Config" }
    let(:arguments) { "#{address} -n" }

    it { is_expected.to have_exit_status(0) }
    it { expect(stderr).to include("would push it to #{origin}") }
  end

  describe "with a profile, as a dry run" do
    let(:arguments) { "#{address} -n" }

    it { is_expected.to have_exit_status(0) }
    it { expect(stderr).to include("is a profile already, so it is published as it is", "would push it to #{address}", "left alone when it is a profile") }
    it { expect(FakeGh.calls(state)).to be_empty }
  end
end
