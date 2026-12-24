# frozen_string_literal: true

require_relative "../../../support/fake_gh"
require_relative "../checkout/profile_repository"

RSpec.describe Dot::Agent::Publish::Committer do
  subject(:committer) { described_class.new }

  include_context "with a fake gh"

  let(:directory) { File.join(root, "profile") }
  let(:hooks) { File.join(root, "hooks") }

  before do
    FileUtils.mkdir_p(directory)
    File.write(File.join(directory, "one.txt"), "1")
    File.write(File.join(directory, "two.txt"), "2")
    ProfileRepository.git(directory, "init", "--quiet", "--initial-branch=main")
  end

  # @return [Boolean] whether the profile has a commit
  def committed?
    ProfileRepository.git(directory, "rev-parse", "--verify", "--quiet", "HEAD")
    true
  rescue RuntimeError
    false
  end

  describe "#identity!" do
    it { expect { committer.identity! }.not_to raise_error }
    it { expect { committer.identity!(directory) }.not_to raise_error }

    # With an empty configuration git still has an answer for `git var`: a
    # guess made of the login and the host name. That is not a person.
    describe "when the global configuration is empty" do
      let(:identity) { false }

      it { expect { committer.identity! }.to raise_error(Dot::Agent::ConfigError, /no user\.name and user\.email configured.*git config --global user\.name.*git config --global user\.email/m) }
      it { expect { committer.identity!(directory) }.to raise_error(Dot::Agent::ConfigError, /cannot commit as you/) }
    end
  end

  describe "#identity! when the global configuration is empty but the repository has an identity of its own" do
    let(:identity) { false }

    before do
      ProfileRepository.git(directory, "config", "user.name", "Ada Lovelace")
      ProfileRepository.git(directory, "config", "user.email", "ada.lovelace@analytical.example")
    end

    it { expect { committer.identity!(directory) }.not_to raise_error }
    it { expect { committer.identity! }.to raise_error(Dot::Agent::ConfigError) }
  end

  describe "#commit" do
    before { committer.commit(directory) }

    it "checks the file count, branch, checks the files", :aggregate_failures do
      expect(committer.file_count(directory)).to eq(2)
      expect(committer.branch(directory)).to eq("main")
      expect(File.read(File.join(directory, ".git", "logs", "HEAD"))).to include("Start my dot-agent profile")
      expect(File.read(File.join(directory, ".git", "logs", "HEAD"))).to include("Alan Turing <alan.turing@manchester.edu>")
    end
  end

  describe "#commit when the global configuration is empty" do
    let(:identity) { false }

    it { expect { committer.commit(directory) }.to raise_error(Dot::Agent::ConfigError, /cannot commit as you/) }

    it "makes no commit, and so publishes nobody's guess" do
      expect { committer.commit(directory) }.to raise_error(Dot::Agent::ConfigError)
      expect(committed?).to be(false)
    end
  end

  describe "#commit when a hook refuses" do
    let(:git_extra_config) { "[core]\n\thooksPath = #{hooks}\n" }

    before do
      FileUtils.mkdir_p(hooks)
      File.write(File.join(hooks, "pre-commit"), "#!/bin/sh\necho 'hook says no' >&2\nexit 1\n")
      File.chmod(0o755, File.join(hooks, "pre-commit"))
    end

    it { expect { committer.commit(directory) }.to raise_error(Dot::Agent::ConfigError, /git commit failed: .*hook says no/m) }
  end

  describe "#commit when signing fails" do
    let(:git_extra_config) { "[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = /usr/bin/false\n" }

    it { expect { committer.commit(directory) }.to raise_error(Dot::Agent::ConfigError, /git commit failed/) }
  end

  describe "when git cannot stage" do
    before { FileUtils.touch(File.join(directory, ".git", "index.lock")) }

    it { expect { committer.commit(directory) }.to raise_error(Dot::Agent::ConfigError, /git add failed: .*index\.lock/m) }
  end

  describe "when there is no repository to commit in" do
    it { expect { committer.commit(File.join(root, "nowhere")) }.to raise_error(Dot::Agent::ConfigError, /cannot change to/) }
  end

  describe "#file_count and #branch where there is no repository" do
    it { expect { committer.file_count(File.join(root, "nowhere")) }.to raise_error(Dot::Agent::ConfigError, /git ls-files failed: /) }
    it { expect { committer.branch(File.join(root, "nowhere")) }.to raise_error(Dot::Agent::ConfigError, /git symbolic-ref failed: /) }
  end
end
