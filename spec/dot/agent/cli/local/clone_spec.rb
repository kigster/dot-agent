# frozen_string_literal: true

require_relative "../../checkout/profile_repository"

RSpec.describe Dot::Agent::CLI::Local::Clone, type: :aruba do
  subject(:command) { last_command_started }

  let(:scratch) { expand_path("scratch") }
  let(:home) { expand_path("home") }
  let(:default_profile) { File.join(home, ".config", "dot-agent", "profile") }
  let(:remote) { ProfileRepository.shared }
  let(:flags) { "" }
  # What is on disk before the run, set up by the example group that needs it.
  let(:given) { nil }
  let(:argv) { "dota local clone #{remote} #{flags}" }

  before do
    FileUtils.mkdir_p([scratch, home])
    ProfileRepository::ENVIRONMENT.merge("HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"))
                                  .each { |name, value| set_environment_variable(name, value) }
    given
    run_command_and_stop(argv, fail_on_error: false)
  end

  describe "into the default profile directory" do
    it { is_expected.to have_exit_status(0) }
    its(:stdout) { is_expected.to eq("") }
    it { is_expected.to have_output_on_stderr(/Cloned .*private-profile\.git into #{Regexp.escape(default_profile)}/) }
    it { is_expected.to have_output_on_stderr(/`dota config validate`, then `dota install --dry-run`, then `dota install`/) }

    it "clones the repository" do
      expect(File.read(File.join(default_profile, "config", "AGENTS.md"))).to eq("# Instructions\n")
    end

    it "creates the parent directories" do
      expect(File.directory?(File.dirname(default_profile))).to be(true)
    end

    it "leaves no scratch directory" do
      expect(Dir.children(File.dirname(default_profile))).to eq(["profile"])
    end

    it "makes the directory private to the user" do
      expect(File.stat(default_profile).mode & 0o777).to eq(0o700)
    end
  end

  describe "with --profile" do
    let(:other) { File.join(scratch, "deep", "er", "profile") }
    let(:flags) { "--profile #{other}" }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output_on_stderr(/dota install --dry-run --profile #{Regexp.escape(other)}/) }

    it "makes the directory private to the user" do
      expect(File.stat(other).mode & 0o777).to eq(0o700)
    end

    it "clones there, and nowhere else" do
      expect([File.file?(File.join(other, ".dot-agent.yml")), File.exist?(default_profile)]).to eq([true, false])
    end
  end

  describe "with --dry-run" do
    let(:flags) { "--dry-run" }

    it { is_expected.to have_exit_status(0) }
    it { is_expected.to have_output_on_stderr(/Would clone .*private-profile\.git into #{Regexp.escape(default_profile)}/) }

    it "writes nothing" do
      expect(File.exist?(File.join(home, ".config"))).to be(false)
    end

    describe "when the repository does not exist" do
      let(:argv) { "dota local clone #{scratch}/missing.git -n" }

      it { is_expected.to have_exit_status(0) }
    end

    describe "when the destination is taken" do
      let(:given) do
        FileUtils.mkdir_p(default_profile)
        File.write(File.join(default_profile, "mine.txt"), "mine")
      end

      it { is_expected.to have_exit_status(78) }
    end
  end

  describe "into an existing empty directory" do
    let(:argv) { "dota local clone #{remote} --profile #{empty}" }
    let(:empty) { File.join(scratch, "empty") }

    let(:given) { FileUtils.mkdir_p(empty, mode: 0o755) }

    it { is_expected.to have_exit_status(0) }

    it "makes it private to the user" do
      expect(File.stat(empty).mode & 0o777).to eq(0o700)
    end

    it "fills it" do
      expect(File.file?(File.join(empty, "config", "configuration.yml"))).to be(true)
    end
  end

  describe "into a directory that holds files" do
    let(:taken) { File.join(scratch, "taken") }
    let(:argv) { "dota local clone #{remote} --profile #{taken}" }

    let(:given) do
      FileUtils.mkdir_p(taken)
      File.write(File.join(taken, "notes.txt"), "keep me")
    end

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output_on_stderr(/#{Regexp.escape(taken)} already holds notes\.txt; clone never writes over it/) }

    it "leaves it untouched" do
      expect(Dir.children(taken)).to eq(["notes.txt"])
    end

    it "leaves no scratch directory beside it" do
      expect(Dir.children(scratch)).not_to include(a_string_starting_with(".taken"))
    end
  end

  describe "into an existing git checkout" do
    let(:taken) { File.join(scratch, "checkout") }
    let(:argv) { "dota local clone #{remote} --profile #{taken}" }

    let(:given) do
      FileUtils.mkdir_p(taken)
      ProfileRepository.git(taken, "init", "--quiet")
    end

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output_on_stderr(/already a git checkout; update it with `git -C #{Regexp.escape(taken)} pull`/) }
  end

  describe "from a repository that is not a profile" do
    let(:remote) { ProfileRepository.create(scratch, files: { "README.md" => "# hi\n", "config/AGENTS.md" => "x\n" }) }

    it "leaves nothing behind", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(command).to have_output_on_stderr(%r{no \.dot-agent\.yml and no config/configuration\.yml})
      expect(command).to have_output_on_stderr(/Nothing was written/)
      expect(File.exist?(File.join(home, ".config"))).to be(false)
    end
  end

  describe "from a repository with the marker but no configuration" do
    let(:remote) { ProfileRepository.create(scratch, files: ProfileRepository::PROFILE.slice(".dot-agent.yml")) }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output_on_stderr(%r{has no config/configuration\.yml\.}) }
  end

  describe "from a repository that does not exist" do
    let(:remote) { File.join(scratch, "nowhere.git") }

    it { is_expected.to have_exit_status(78) }
    it { is_expected.to have_output_on_stderr(/git clone of .*nowhere\.git failed/) }
    its(:stdout) { is_expected.to eq("") }

    it "leaves nothing behind" do
      expect(File.exist?(File.join(home, ".config"))).to be(false)
    end
  end

  describe "with a repository that starts with a dash" do
    let(:remote) { "--upload-pack=touch #{scratch}/pwned" }
    let(:argv) { ["dota", "local", "clone", "--", remote].shelljoin }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output_on_stderr(/starts with '-'/) }

    it "runs nothing" do
      expect([File.exist?(File.join(scratch, "pwned")), File.exist?(File.join(home, ".config"))]).to eq([false, false])
    end
  end

  describe "with credentials in the URL" do
    let(:remote) { "https://ghp_ABCDEF123456@github.com/alan/profile.git" }

    it { is_expected.to have_exit_status(64) }
    it { is_expected.to have_output_on_stderr(/put no credentials in the URL; use an ssh key, `gh auth setup-git` or a git credential helper/) }
    it { is_expected.not_to have_output(/ghp_ABCDEF123456/) }

    it "runs nothing" do
      expect(File.exist?(File.join(home, ".config"))).to be(false)
    end
  end

  describe "without a repository" do
    let(:argv) { "dota local clone" }

    it { is_expected.to have_exit_status(1) }
  end
end
