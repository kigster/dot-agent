# frozen_string_literal: true

RSpec.describe Dot::Agent::Checkout::Repository do
  describe ".parse" do
    subject(:repository) { described_class.parse(value) }

    describe "with an SSH address" do
      let(:value) { " git@github.com:alan/profile " }

      its(:location) { is_expected.to eq("git@github.com:alan/profile") }
    end

    describe "with a local path" do
      let(:value) { "../profile.git" }

      its(:location) { is_expected.to eq("../profile.git") }
    end

    describe "with nothing" do
      let(:value) { nil }

      it { expect { repository }.to raise_error(Dot::Agent::UsageError, /needs the repository/) }
    end

    describe "with something git would read as an option" do
      let(:value) { "--upload-pack=touch pwned" }

      it { expect { repository }.to raise_error(Dot::Agent::UsageError, /starts with '-'/) }
    end

    describe "with a URL that starts with a dash" do
      let(:value) { "-https://alan:s3cret@github.com/alan/profile.git" }

      it { expect { repository }.to raise_error(Dot::Agent::UsageError, /\A(?!.*s3cret)/) }
    end

    ["https://github.com/alan/my profile.git", "git@github.com:alan/my\tprofile.git", "my profile.git"].each do |text|
      describe "with whitespace in #{text.inspect}" do
        let(:value) { text }

        it { expect { repository }.to raise_error(Dot::Agent::UsageError, /whitespace/) }
      end
    end

    ["file:///srv/my git/profile.git", "/srv/my git/profile.git", "./my profile.git", "../my profile.git", "~/my profile.git"].each do |path|
      describe "with the local path #{path.inspect}" do
        let(:value) { path }

        its(:location) { is_expected.to eq(path) }
      end
    end
  end

  describe ".parse with credentials in the URL" do
    subject(:repository) { described_class.parse(value) }

    [
      "https://alan:s3cret@github.com/alan/profile.git",
      "https://ghp_ABCDEF123456@github.com/alan/profile.git",
      "https://:tok9999@github.com/alan/profile.git",
      "https://alan:p@ss@github.com/alan/profile.git",
      "git://alan@github.com/alan/profile.git",
      "ssh://alan:s3cret@github.com/alan/profile.git",
      "alan:s3cret@github.com:alan/profile.git",
      "https://alan:s3 cret@github.com/alan/profile.git",
      "https:/alan:s3cret@github.com/alan/profile.git"
    ].each do |url|
      describe url do
        let(:value) { url }

        it { expect { repository }.to raise_error(Dot::Agent::UsageError, "put no credentials in the URL; use an ssh key, `gh auth setup-git` or a git credential helper") }
      end
    end
  end

  describe ".parse with an SSH user name" do
    subject { described_class.parse("ssh://git@github.com/alan/profile.git") }

    its(:location) { is_expected.to eq("ssh://git@github.com/alan/profile.git") }
  end

  describe ".redact" do
    subject { described_class.redact("https://alan:s3cret@github.com/x and https://ghp_TOKEN@github.com/y") }

    it { is_expected.to eq("https://***@github.com/x and https://***@github.com/y") }
  end

  describe "#display" do
    subject { described_class.new(location:).display }

    describe "with a password in the URL, which parse would refuse" do
      let(:location) { "https://alan:s3cret@github.com/alan/profile.git" }

      it { is_expected.to eq("https://***@github.com/alan/profile.git") }
    end

    describe "with a user name in an SSH URL" do
      let(:location) { "ssh://git@github.com/alan/profile.git" }

      it { is_expected.to eq(location) }
    end
  end
end
