# frozen_string_literal: true

RSpec.describe Dot::Agent::Publish::Plan do
  subject(:plan) { described_class.parse(repo:) }

  let(:repo) { "my-dot-agent-config" }

  describe "with a plain name" do
    its(:name) { is_expected.to eq("my-dot-agent-config") }
    its(:remote) { is_expected.to be_nil }
    its(:owner) { is_expected.to be_nil }
    it("asks for the owner") { expect(plan.address { "alan-turing" }.location).to eq("git@github.com:alan-turing/my-dot-agent-config.git") }
    it { is_expected.to be_github }
  end

  describe "with an owner" do
    let(:repo) { "alan-turing/my.dot_agent-config" }

    its(:owner) { is_expected.to eq("alan-turing") }
    it("asks nothing") { expect(plan.address { raise "asked" }.location).to eq("git@github.com:alan-turing/my.dot_agent-config.git") }
  end

  describe "with an address" do
    let(:repo) { "git@git.example.com:alan/config.git" }

    its(:remote) { is_expected.to have_attributes(location: repo) }
    its(:name) { is_expected.to be_nil }
    its(:owner) { is_expected.to be_nil }
    it { is_expected.not_to be_github }
  end

  ["", "-leading", "a b", "a..b", "..", "a/b/c", "a/", "a/-b", "ünï", "a\nb", "name;rm", "backup.git/x/y"].each do |bad|
    describe "with the name #{bad.inspect}" do
      let(:repo) { bad }

      it { expect { plan }.to raise_error(Dot::Agent::UsageError, /is not a repository name/) }
    end
  end

  # A token pasted without the https:// in front of it.
  %w[ghp_TOKEN@github.com/alan/config ghp_TOKEN@github.com/alan/config.git].each do |pasted|
    describe "with #{pasted.inspect}" do
      let(:repo) { pasted }

      it { expect { plan }.to raise_error(Dot::Agent::UsageError, /\A(?!.*ghp_TOKEN).*\*\*\*@github\.com/) }
    end
  end

  # A name ending in .git is a relative path typed without ./, not a GitHub repository.
  %w[backup.git profiles/foo.git].each do |path|
    describe "with #{path.inspect}" do
      let(:repo) { path }

      it { expect { plan }.to raise_error(Dot::Agent::UsageError, %r{reads as a path.*\(\./#{Regexp.escape(path)}\)}) }
    end
  end

  # git runs in the profile directory, so a path it was given relative to the
  # directory the user typed it in would point somewhere else.
  describe "with an address that is a path" do
    {
      "../work/backup.git" => File.expand_path("../work/backup.git"),
      "./backup.git" => File.expand_path("backup.git"),
      "~/backups/profile.git" => File.expand_path("~/backups/profile.git"),
      "/srv/git/my profile.git" => "/srv/git/my profile.git",
      "~/with space/p.git" => File.expand_path("~/with space/p.git"),
      "./here/../there.git" => File.expand_path("there.git")
    }.each do |typed, absolute|
      describe typed.inspect do
        let(:repo) { typed }

        its("remote.location") { is_expected.to eq(absolute) }
        its("remote.display") { is_expected.to eq(absolute) }
      end
    end
  end

  describe "with an address that is not a path" do
    [
      "git@git.example.com:alan/config.git", "git.example.com:alan/config.git", "https://git.example.com/alan/config.git",
      "ssh://git@git.example.com/alan/config.git", "file:///srv/git/config.git", "ext::ssh git.example.com %S config"
    ].each do |address|
      describe address.inspect do
        let(:repo) { address }

        its("remote.location") { is_expected.to eq(address) }
      end
    end
  end

  describe "with an address on github.com" do
    %w[
      git@github.com:alan-turing/config git@github.com:alan-turing/config.git git@github.com:/alan-turing/config.git github.com:alan-turing/config
      https://github.com/alan-turing/config https://github.com/alan-turing/config.git https://github.com/alan-turing/config/
      https://www.github.com/alan-turing/config http://github.com/alan-turing/config https://GitHub.com/alan-turing/config
      ssh://git@github.com/alan-turing/config.git ssh://git@github.com:22/alan-turing/config ssh://git@ssh.github.com:443/alan-turing/config.git
      git+ssh://git@github.com/alan-turing/config ssh+git://git@github.com/alan-turing/config git://github.com/alan-turing/config
      org-1234@github.com:alan-turing/config
    ].each do |address|
      describe address.inspect do
        let(:repo) { address }

        it { expect(described_class.slug(plan.address.location)).to eq("alan-turing/config") }
        its("remote.location") { is_expected.to eq(address) }
        it { is_expected.not_to be_github }
      end
    end

    describe "whose repository has a dot in its name" do
      let(:repo) { "git@github.com:alan-turing/my.config.git" }

      it { expect(described_class.slug(plan.address.location)).to eq("alan-turing/my.config") }
    end
  end

  describe "with an address that is no repository on github.com" do
    %w[
      git@git.example.com:alan/config.git https://github.com.example.com/alan/config https://notgithub.com/alan/config
      https://git.example.com/github.com/alan/config git@github-work:alan/config https://github.com/alan https://github.com/alan/config/tree/main
      https://gist.github.com/alan/config git@github.com:alan/-config /srv/github.com/alan/config
    ].each do |address|
      describe address.inspect do
        let(:repo) { address }

        it { expect(described_class.slug(plan.address.location)).to be_nil }
      end
    end
  end

  describe "with a name at GitHub's limits" do
    it { expect(described_class.parse(repo: "a" * 100).name.length).to eq(100) }
    it { expect(described_class.parse(repo: "#{"o" * 39}/#{"a" * 100}").owner.length).to eq(39) }
    it { expect { described_class.parse(repo: "a" * 101) }.to raise_error(Dot::Agent::UsageError, /at most 100 characters/) }
    it { expect { described_class.parse(repo: "#{"o" * 40}/x") }.to raise_error(Dot::Agent::UsageError, /39 for the owner/) }
  end

  describe "with an address that carries credentials" do
    let(:repo) { "https://alan:s3cret@git.example.com/config.git" }

    it { expect { plan }.to raise_error(Dot::Agent::UsageError, /no credentials/) }
  end

  describe "with an address that looks like an option" do
    let(:repo) { "--upload-pack=evil:x" }

    it { expect { plan }.to raise_error(Dot::Agent::UsageError, /as an option/) }
  end
end
