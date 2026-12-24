# frozen_string_literal: true

require_relative "../../../../support/github_addresses"

# What REPO turns out to be on GitHub, with nobody at a terminal. The
# questions are in generate_questions_spec.
RSpec.describe Dot::Agent::CLI::Local::Generate, "#at_github", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with github.com on this disk"

  let(:arguments) { address }
  let(:switches) { [] }
  # The files of the repository that is there already; nil when there is none.
  let(:files) { nil }
  let(:stderr) { command.stderr }
  let(:creations) { FakeGh.calls(state).grep(/create/) }
  let(:creation) { "repo create github.com/alan-turing/my-dot-agent-config --private" }
  let(:push) { "git -C #{profile} remote add origin #{address} && git -C #{profile} push -u origin HEAD" }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    switches.each { |marker| FileUtils.touch(File.join(state, marker)) }
    on_github(files) if files
    run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
  end

  shared_examples "a refusal" do |status, *said|
    it "exits as expected, creates nothing", :aggregate_failures do
      expect(subject).to have_exit_status(status)
      expect(stderr).to include(*said, "Nothing was changed")
      expect(File).not_to exist(File.join(home, ".config"))
      expect(creations).to be_empty
    end
  end

  %w[git@github.com:alan-turing/my-dot-agent-config https://github.com/alan-turing/my-dot-agent-config.git ssh://git@github.com/alan-turing/my-dot-agent-config].each do |typed|
    describe "when there is no repository at #{typed}" do
      let(:address) { typed }

      it "creates it, private, and nothing more, keeps the address as it was typed", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(creations).to eq([creation])
        expect(stderr).to include("private GitHub repository #{typed}, created by dota")
        expect(stderr).to include("published the profile to #{typed} (private)", "`dota local clone #{typed}`")
        expect(HermeticGit.git(profile, "config", "remote.origin.url").strip).to eq(typed)
        expect(remote_subjects).to eq("Start my dot-agent profile\n")
      end
    end
  end

  %w[git@github.com:alan-turing/my-dot-agent-config my-dot-agent-config alan-turing/my-dot-agent-config].each do |typed|
    describe "when the repository #{typed} is there and blank" do
      let(:files) { {} }
      let(:switches) { ["exists"] }
      let(:address) { typed }

      it_behaves_like "a refusal", 64, "exists and is blank; pass -y"

      describe "with -y" do
        let(:arguments) { "#{typed} -y" }

        it "exits 0, checks the creations, remote subjects", :aggregate_failures do
          expect(command).to have_exit_status(0)
          expect(creations).to be_empty
          expect(stderr).to match(/push to \S+, which is blank$/)
          expect(remote_subjects).to eq("Start my dot-agent profile\n")
        end
      end
    end

    describe "when the repository #{typed} is there and holds something else, even with -y" do
      let(:files) { { "README.md" => "Mine\n" } }
      let(:switches) { ["exists"] }
      let(:arguments) { "#{typed} -y" }

      it_behaves_like "a refusal", 78, "is not a dot-agent profile: it has no .dot-agent.yml", "run this at a terminal to decide", "-y does not"

      it { expect(remote_subjects).to eq("Something else\n") }
    end

    # Configured or not: what `generate` published a minute ago is a profile too.
    [{}, { "config/configuration.yml" => "sources: []\n" }].each do |configuration|
      describe "when the repository #{typed} is there and is a profile #{configuration.empty? ? "not yet configured" : "in use"}" do
        let(:files) { { ".dot-agent.yml" => "type: personal-profile\n", **configuration } }
        let(:switches) { ["exists"] }
        let(:arguments) { typed }

        it_behaves_like "a refusal", 64, "is a dot-agent profile already; pass -y to clone it"

        describe "with -y" do
          let(:arguments) { "#{typed} -y" }

          it "clones it, pushes nothing", :aggregate_failures do
            expect(command).to have_exit_status(0)
            expect(HermeticGit.git(profile, "log", "--format=%s")).to eq("Something else\n")
            expect(remote_subjects).to eq("Something else\n")
            expect(stderr).to include(configuration.empty? ? "Next: `dota configure`" : "`dota install`")
          end
        end
      end
    end

    %w[public internal].each do |kind|
      describe "when the repository #{typed} is there and #{kind}, even with -y" do
        let(:files) { {} }
        let(:switches) { ["exists", kind] }
        let(:arguments) { "#{typed} -y" }

        it_behaves_like "a refusal", 78, "alan-turing/my-dot-agent-config is #{kind.upcase}, and a profile is private",
                        "gh repo edit github.com/alan-turing/my-dot-agent-config --visibility private --accept-visibility-change-consequences"

        it { expect(HermeticGit.git(remote_repository, "for-each-ref")).to eq("") }
      end
    end
  end

  # GitHub's HEAD names a branch that exists; a bare repository elsewhere need not.
  describe "when the profile is on a branch HEAD does not name" do
    let(:files) { { ".dot-agent.yml" => "type: personal-profile\n" } }
    let(:arguments) { "#{address} -y" }

    before do
      FileUtils.rm_rf(profile)
      HermeticGit.git(remote_repository, "symbolic-ref", "HEAD", "refs/heads/master")
      run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
    end

    it "exits 0, checks the files", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(File).to exist(File.join(profile, ".dot-agent.yml"))
    end
  end

  # gh looks as one account and git as another.
  describe "when git can read a blank repository gh does not see" do
    let(:address) { "git@github.com:grace-hopper/config" }
    let(:remote_repository) { File.join(state, "remotes", "grace-hopper", "config") }
    let(:files) { {} }
    let(:arguments) { "#{address} -y" }

    it "exits 0, checks the creations, remote subjects", :aggregate_failures do
      expect(command).to have_exit_status(0)
      expect(creations).to be_empty
      expect(remote_subjects).to eq("Start my dot-agent profile\n")
    end
  end

  describe "when gh cannot create the repository" do
    let(:switches) { ["create-fails"] }

    it "offers no push to a repository that is not there", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(stderr).to include("publishing failed: HTTP 502: Bad Gateway", "gh is signed in as alan-turing\n")
      expect(stderr).not_to include("over https")
    end

    it { expect(stderr).to include("To retry: gh #{creation} && #{push}\n") }

    describe "for another account" do
      let(:address) { "git@github.com:grace-hopper/config" }

      it { expect(stderr).to include("gh is signed in as alan-turing, and the repository would belong to grace-hopper. Switch with `gh auth switch`, or name one of yours: `dota local generate alan-turing/config`") }
    end

    describe "because of a token in the environment" do
      let(:tokens) { { "GH_TOKEN" => "s3cret", "GITHUB_TOKEN" => "" } }

      it "says 'gh is signed in as alan-turing'", :aggregate_failures do
        expect(stderr).to include("gh is signed in as alan-turing (GH_TOKEN is set, and gh uses it instead of its own login)")
        expect(stderr).not_to include("s3cret")
      end
    end

    describe "and the printed command is run once gh works" do
      before { FileUtils.rm(File.join(state, "create-fails")) }

      it "publishes the profile that was left" do
        expect(system(stderr[/To retry: (.*)$/, 1], out: File::NULL, err: File::NULL)).to be(true)
        expect(remote_subjects).to eq("Start my dot-agent profile\n")
      end
    end

    describe "and the same command is run once gh works" do
      before do
        FileUtils.rm(File.join(state, "create-fails"))
        run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
      end

      it "exits 0, checks the remote subjects", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(remote_subjects).to eq("Start my dot-agent profile\n")
      end
    end
  end

  describe "when gh creates the repository and then fails" do
    let(:switches) { ["create-half"] }

    it { is_expected.to have_exit_status(78) }
    it { expect(stderr).to include("HTTP 504", "alan-turing/my-dot-agent-config exists on GitHub now, and your profile is not in it yet", "To retry: #{push}\n") }
  end

  # git's ssh is `false` here, and only https reaches the repository.
  describe "when the push over ssh fails after the repository was created" do
    let(:arguments) { "my-dot-agent-config" }
    let(:github_config) { "[url \"#{state}/remotes/\"]\n\tinsteadOf = https://github.com/\n" }
    let(:https) { stderr[/^.*push over https: (.*)$/, 1] }

    it "publishes with the https command", :aggregate_failures do
      expect(command).to have_exit_status(78)
      expect(creations).to eq([creation])
      expect(stderr).to include("exists on GitHub now, and your profile is not in it yet", "To retry: git -C #{profile} push -u origin HEAD\n")
      expect(https).to eq("git -C #{profile} remote set-url origin https://github.com/alan-turing/my-dot-agent-config.git && git -C #{profile} push -u origin HEAD")
      expect(system(https, out: File::NULL, err: File::NULL)).to be(true)
      expect(remote_subjects).to eq("Start my dot-agent profile\n")
    end
  end

  describe "when gh sees a repository that git cannot read over ssh" do
    let(:arguments) { "my-dot-agent-config" }
    let(:switches) { ["exists"] }
    let(:github_config) { "" }

    it_behaves_like "a refusal", 78, "without an ssh key, name it as https://github.com/alan-turing/my-dot-agent-config.git"
  end

  describe "when gh cannot answer and git cannot read the repository" do
    let(:switches) { ["view-broken"] }

    it_behaves_like "a refusal", 78, "cannot read git@github.com:alan-turing/my-dot-agent-config", "dota creates it through gh, and gh did not answer: cannot check", "error connecting"
  end

  describe "when gh is not installed and the repository is there" do
    let(:files) { {} }
    let(:git_only_bin) { File.join(root, "only-git").tap { FileUtils.mkdir_p(it) && FileUtils.ln_sf(ProfileRepository::GIT, File.join(it, "git")) } }
    let(:world_environment) { super().merge("PATH" => git_only_bin) }
    let(:arguments) { "#{address} -y" }

    it_behaves_like "a refusal", 78, "cannot tell whether alan-turing/my-dot-agent-config is public", "not installed", "run this at a terminal"
  end

  describe "with --dry-run" do
    let(:arguments) { "#{address} -n" }

    it { is_expected.to have_exit_status(0) }
    it { expect(stderr).to include("push it to #{address}: created on GitHub, private, when it does not exist; after asking you when it is blank or not a profile; cloned instead, after asking you, when it is a profile; refused when it is public") }
    it { expect(FakeGh.calls(state)).to be_empty }
    it { expect(File).not_to exist(File.join(home, ".config")) }
  end
end
