# frozen_string_literal: true

# What looks like a secret in a file that is about to be committed. The values
# are made up, and joined here so that no scanner takes this file for a leak.
# rubocop:disable-next Style/StringConcatenation
RSpec.describe Dot::Agent::Secrets do
  subject(:findings) { described_class.new(rules_file: Dot::Agent::Paths.default(env: {}).secret_rules).scan(file) }

  let(:directory) { Dir.mktmpdir("secrets") }
  let(:name) { "notes.md" }
  let(:file) { File.join(directory, name) }
  let(:text) { "" }

  before { File.binwrite(file, text) }
  after { FileUtils.rm_rf(directory) }

  random = %w[x7Kq9 mZ2pL 4vR8t W3nB6 yH1cF 5sJ0d GaQeU].join
  {
    'export OPENAI_API_KEY="' + "abcdefgh12345678\"" => "a password or token",
    'GITHUB_TOKEN="' + "abcdefgh1234567890\"" => "a password or token",
    'DB_PASSWORD="' + "correct-horse-9\"" => "a password or token",
    'password = "' + "correct-horse\"" => "a password",
    'client_secret = "GOCSPX-' + "abcdefgh1234\"" => "a password or token",
    'accessToken: "' + "abcd1234efgh\"" => "a password or token",
    "OPENAI_API_KEY=" + "abcdefgh12345678" => "a password or token",
    "token: " + "abcdefgh1234567890" => "a password or token",
    "aws_secret_access_key = " + random => "a password or token",
    "Authorization: Bearer " + "abc123def456ghi789" => "a bearer token",
    "postgres://ada:" + "password@host/x" => "a password in an address",
    "//registry.npmjs.org/:_authToken=npm_" + "x7Kq9mZ2pL4vR8tW3nB6yH1cF5sJ0dGaQeUi" => /npm access token/,
    "ghp_" + "x7Kq9mZ2pL4vR8tW3nB6yH1cF5sJ0dGaQeUi" => /GitHub Personal Access Token/,
    "key AKIA" + "Z7Q2M5K3W6R4T2YB" => /AWS/,
    "Use sk-or-v1-" + ("3f9a0c7e1b5d2864" * 4) + " here" => "an API key",
    "Use sk-" + ("3f9a0c7e1b5d2864" * 2) + " here" => "an API key",
    "-----BEGIN RSA PRIVATE KEY-----\n#{random * 3}\n-----END RSA PRIVATE KEY-----" => /Private Key/
  }.each do |line, what|
    describe "the line #{line[0, 24].inspect}..." do
      let(:text) { "first\n#{line}\nlast\n" }

      it { is_expected.to contain_exactly(have_attributes(line: 2, what:)) }
    end
  end

  ["max_tokens: 4096", "token: string", "password: required", 'token = os.environ["TOKEN1"]', "api_key: ${API_KEY1}", "secret: <your-secret-1>",
   "https://example.com:8080/a@b", "key: value1234", "git@github.com:ada/tools.git", "Use a bearer token for the request.", "\xFF\x00\xFE password"].each do |line|
    describe "the harmless line #{line.inspect}" do
      let(:text) { "#{line}\n" }

      it { is_expected.to be_empty }
    end
  end

  %w[.env .env.production server.pem id_ed25519 .netrc credentials].each do |suspicious|
    describe "a file named #{suspicious}" do
      let(:name) { suspicious }

      it { is_expected.to contain_exactly(have_attributes(line: nil)) }
    end
  end

  %w[.env.example .envrc].each do |harmless|
    describe "a file named #{harmless}, with nothing in it" do
      let(:name) { harmless }

      it { is_expected.to be_empty }
    end
  end

  describe "a secret in an .envrc" do
    let(:name) { ".envrc" }
    let(:text) { "export API_TOKEN=#{"abcdefgh" + "1234567890"}\n" }

    it { is_expected.to contain_exactly(have_attributes(line: 1)) }
  end

  it "raises no false alarm on the skills and documents of this repository" do
    root = File.expand_path("../../..", __dir__)
    shipped = Dir.glob(%w[resources/**/* docs/**/* *.md], File::FNM_DOTMATCH, base: root).map { File.join(root, it) }.select { File.file?(it) }
    scanner = described_class.new(rules_file: Dot::Agent::Paths.default(env: {}).secret_rules)
    expect(shipped.reject { scanner.scan(it).empty? }).to be_empty
  end

  describe "a secret far into a large file" do
    let(:text) { "#{"nothing to see\n" * 700_000}token: #{"abcdefgh" + "1234567890"}\n" }

    it { is_expected.to contain_exactly(have_attributes(line: 700_001)) }
  end

  describe "a secret across the border of two parts" do
    let(:text) { "#{"x" * (described_class::WINDOW - 11)}\ntoken: #{"abcdefgh" + "1234567890"}\nend\n" }

    it { is_expected.to contain_exactly(have_attributes(line: 2)) }
  end

  it "reads the rules of gitleaks without a warning on the terminal" do
    expect { described_class.new(rules_file: Dot::Agent::Paths.default(env: {}).secret_rules) }.not_to output.to_stderr
  end

  describe "a file that cannot be read" do
    before { File.chmod(0, file) }

    it { is_expected.to contain_exactly(have_attributes(line: nil, what: "something that could not be read")) }
  end

  describe "a file that takes too long" do
    let(:text) { "anything" }

    before { allow_any_instance_of(described_class::Rules).to receive(:matches).and_raise(Regexp::TimeoutError) } # rubocop:disable RSpec/AnyInstance

    it { is_expected.to contain_exactly(have_attributes(what: /could not be checked/)) }
  end
end
