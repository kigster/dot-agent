# frozen_string_literal: true

RSpec.describe Dot::Agent::Checkout::Credentials do
  describe ".present?" do
    subject { described_class.present?(address) }

    {
      "https://alan:s3cret@github.com/alan/profile.git" => true,
      "https://ghp_ABCDEF123456@github.com/alan/profile.git" => true,
      "https://:tok9999@github.com/alan/profile.git" => true,
      "https://alan:p@ss@github.com/alan/profile.git" => true,
      "https://@github.com/alan/profile.git" => true,
      "HTTP://alan@github.com/alan/profile.git" => true,
      "git://alan@github.com/alan/profile.git" => true,
      "ftp://alan@example.com/profile.git" => true,
      "ssh://alan:s3cret@github.com/alan/profile.git" => true,
      "alan:s3cret@github.com:alan/profile.git" => true,
      "ssh://git@github.com/alan/profile.git" => false,
      "SSH://git@github.com/alan/profile.git" => false,
      "git+ssh://git@github.com/alan/profile.git" => false,
      "git@github.com:alan/profile.git" => false,
      "https://github.com/alan/profile.git" => false,
      "https://github.com/alan/profile.git?ref=a@b" => false,
      "/srv/git/alan@home/profile.git" => false,
      "../profile@2.git" => false,
      "profile.git" => false
    }.each do |text, refused|
      describe text do
        let(:address) { text }

        it { is_expected.to be(refused) }
      end
    end
  end

  describe ".redact" do
    subject { described_class.redact(text) }

    {
      "failed https://alan:s3cret@host/x.git now" => "failed https://***@host/x.git now",
      "https://ghp_TOKEN@host/x.git" => "https://***@host/x.git",
      "https://:tok@host/x.git" => "https://***@host/x.git",
      "https://alan:p@ss@host/x.git" => "https://***@host/x.git",
      "ssh://alan:pw@host/x.git" => "ssh://***@host/x.git",
      "ssh://git@host/x.git" => "ssh://git@host/x.git",
      "nothing to hide: https://host/x.git" => "nothing to hide: https://host/x.git"
    }.each do |input, masked|
      describe input do
        let(:text) { input }

        it { is_expected.to eq(masked) }
      end
    end
  end
end
