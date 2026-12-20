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
  end

  describe "#display" do
    subject { described_class.new(location:).display }

    describe "with a password in the URL" do
      let(:location) { "https://alan:s3cret@github.com/alan/profile.git" }

      it { is_expected.to eq("https://alan:***@github.com/alan/profile.git") }
    end

    describe "with a user and no password" do
      let(:location) { "ssh://git@github.com/alan/profile.git" }

      it { is_expected.to eq(location) }
    end
  end
end
