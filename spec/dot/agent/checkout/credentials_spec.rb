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
      # Mistyped, so git reads them as something other than a URL with a password.
      "https://alan:pw x@github.com/alan/profile.git" => true,
      "https://alan:pw/x@github.com/alan/profile.git" => true,
      "https:/alan:s3cret@github.com/alan/profile.git" => true,
      "https:/ghp_ABCDEF123456@github.com/alan/profile.git" => true,
      "https:///ghp_ABCDEF123456@github.com/alan/profile.git" => true,
      "https:alan:s3cret@github.com/alan/profile.git" => true,
      "https//alan:s3cret@github.com/alan/profile.git" => true,
      "ssh:/alan:s3cret@github.com/alan/profile.git" => true,
      "alan:s3cret@github.com/alan/profile.git" => true,
      "ssh:/git@github.com/alan/profile.git" => false,
      "ssh://git@github.com/alan/profile.git" => false,
      "SSH://git@github.com/alan/profile.git" => false,
      "git+ssh://git@github.com/alan/profile.git" => false,
      "git@github.com:alan/profile.git" => false,
      "https://github.com/alan/profile.git" => false,
      "https://github.com/alan/profile.git?ref=a@b" => false,
      "https://github.com:8443/alan/a@b.git" => false,
      "https://[::1]/alan/a@b.git" => false,
      "git@github.com:alan/a:b@c.git" => false,
      "ext::ssh alan@github.com %S profile" => false,
      "/srv/git/alan@home/profile.git" => false,
      "/srv/git/alan:x@home/profile.git" => false,
      "./alan:x@home.git" => false,
      "~/alan:x@home.git" => false,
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

  describe ".redact with a byte that is not UTF-8, as in an old file name" do
    subject { described_class.redact("caf\xE9 at https://tok@host/x.git") }

    it { is_expected.to eq("caf? at https://***@host/x.git") }
  end

  describe ".redact with the address a program was given" do
    subject { described_class.redact("fatal: '#{address}/' not found, see https://ghp_TOKEN@host/y", address:) }

    let(:address) { "https:/alan:pw x@host/x.git" }

    it { is_expected.to eq("fatal: '***@host/x.git/' not found, see https://***@host/y") }

    describe "when it is blank" do
      let(:address) { "" }

      it { is_expected.to eq("fatal: '/' not found, see https://***@host/y") }
    end
  end

  describe ".mask" do
    subject { described_class.mask(address) }

    {
      "https://alan:pw x@host/x.git" => "https://***@host/x.git",
      "https://alan:pw/x@host/x.git" => "https://***@host/x.git",
      "https://alan:p@s/s@host/x.git" => "https://***@host/x.git",
      "https:/alan:pw@host/x.git" => "***@host/x.git",
      "alan:pw@host/x.git" => "***@host/x.git",
      "alan:pw@host:x.git" => "***@host:x.git",
      "git@host:x.git" => "git@host:x.git",
      "/srv/a b/x.git" => "/srv/a b/x.git"
    }.each do |input, masked|
      describe input do
        let(:address) { input }

        it { is_expected.to eq(masked) }
      end
    end
  end
end
