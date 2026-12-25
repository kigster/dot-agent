# frozen_string_literal: true

require_relative "../../../../support/github_addresses"

# A private profile reaches the repository that was looked at, or none.
RSpec.describe Dot::Agent::CLI::Local::Generate, "#route", type: :aruba do
  subject(:command) { last_command_started }

  include_context "with github.com on this disk"

  let(:stderr) { command.stderr }
  let(:arguments) { "#{address} -y" }
  let(:switches) { [] }
  let(:blank) { true }
  let(:elsewhere) { File.join(root, "elsewhere.git") }
  let(:refs_everywhere) { [remote_repository, elsewhere].select { File.exist?(it) }.map { HermeticGit.git(it, "for-each-ref") }.join }

  before do
    world_environment.each { |key, value| set_environment_variable(key, value) }
    switches.each { |marker| FileUtils.touch(File.join(state, marker)) }
    HermeticGit.git(root, "init", "--quiet", "--bare", elsewhere)
    on_github if blank
    run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
  end

  shared_examples "a push that is refused" do |*said|
    it "pushes nothing anywhere", :aggregate_failures do
      expect(subject).to have_exit_status(78)
      expect(stderr).to include(*said)
      expect(refs_everywhere).to eq("")
    end
  end

  describe "when GH_HOST names another host" do
    let(:tokens) { { "GH_TOKEN" => "", "GITHUB_TOKEN" => "", "GH_HOST" => "github.example.com" } }

    describe "and the repository on github.com is public" do
      let(:switches) { %w[exists public] }

      it_behaves_like "a push that is refused", "is PUBLIC"
    end

    describe "and there is no repository" do
      let(:blank) { false }
      let(:arguments) { "my-dot-agent-config" }

      it "asks and creates on github.com", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(FakeGh.calls(state)).to all(match(%r{\A(?:repo \w+ github\.com/|api user --hostname github\.com )}))
      end
    end
  end

  # `gh:` stands for GitHub on many machines.
  describe "when insteadOf makes a public repository on github.com of the address" do
    let(:address) { "gh:alan-turing/my-dot-agent-config" }
    let(:git_extra_config) { "[url \"https://github.com/\"]\n\tinsteadOf = gh:\n" }
    let(:switches) { %w[exists public] }

    it_behaves_like "a push that is refused", "is PUBLIC"
  end

  # gh would vouch for the one on github.com, and the profile would go to the other.
  describe "when insteadOf sends an address on github.com to another host" do
    let(:github_config) { "[url \"git@git.example.com:\"]\n\tinsteadOf = git@github.com:\n" }
    let(:switches) { ["exists"] }
    let(:git_ssh) { File.join(gh_bin, "ssh").tap { |ssh| File.write(ssh, "#!/bin/sh\nexec git-upload-pack '#{remote_repository}'\n", perm: 0o755) } }

    it_behaves_like "a push that is refused", "cannot tell whether git@github.com:alan-turing/my-dot-agent-config is public: only GitHub can be asked"
  end

  # ssh's own configuration, and git's ssh, are stand-ins: nothing is connected to.
  { "github.com" => ["is PUBLIC"], "git.example.com" => ["cannot tell whether git@github-work:alan-turing/my-dot-agent-config is public", "run this at a terminal"] }.each do |host, said|
    describe "when the address names an ssh alias of #{host}, which holds a public repository" do
      let(:address) { "git@github-work:alan-turing/my-dot-agent-config" }
      let(:switches) { %w[exists public] }
      let(:git_ssh) do
        File.join(gh_bin, "ssh").tap do |ssh|
          File.write(ssh, <<~SH, perm: 0o755)
            #!/bin/sh
            if [ "$1" = -G ]; then echo "user git"; echo "hostname #{host}"; exit 0; fi
            for last; do :; done
            path=${last#* }
            eval "exec git-upload-pack '#{state}/remotes/'$path"
          SH
        end
      end

      it_behaves_like "a push that is refused", *said
    end
  end

  describe "when pushInsteadOf sends a new profile somewhere else" do
    let(:address) { File.join(root, "blank.git").tap { HermeticGit.git(root, "init", "--quiet", "--bare", it) } }
    let(:git_extra_config) { "[url \"#{elsewhere}\"]\n\tpushInsteadOf = #{File.join(root, "blank.git")}\n" }

    it_behaves_like "a push that is refused", "would push to", "elsewhere.git, which dota did not look at"

    it { expect(File).not_to exist(File.join(home, ".config")) }
  end

  describe "with a profile that has a pushurl" do
    let(:pushurls) { [elsewhere] }

    before do
      HermeticGit.git(remote_repository, "update-ref", "-d", "refs/heads/main")
      pushurls.each { HermeticGit.git(profile, "config", "--add", "remote.origin.pushurl", it) }
      run_command_and_stop("dota local generate #{arguments}", fail_on_error: false)
    end

    it_behaves_like "a push that is refused", "elsewhere.git, which dota did not look at"

    describe "beside the address itself" do
      let(:pushurls) { [address, elsewhere] }

      it_behaves_like "a push that is refused", "elsewhere.git, which dota did not look at"
    end

    describe "that is the same repository over https" do
      let(:pushurls) { ["https://github.com/alan-turing/my-dot-agent-config"] }

      it "exits 0, checks the remote subjects", :aggregate_failures do
        expect(command).to have_exit_status(0)
        expect(remote_subjects).to eq("Start my dot-agent profile\n")
      end
    end
  end
end
