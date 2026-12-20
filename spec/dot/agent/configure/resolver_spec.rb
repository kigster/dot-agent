# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Resolver do
  subject(:argv) { described_class.new(env).call("c.yml", with:) }

  let(:env) { { "PATH" => bin } }
  let(:with) { nil }
  let(:bin) { Dir.mktmpdir("resolver-") }

  before { FileUtils.touch(File.join(bin, "code")).each { FileUtils.chmod(0o755, it) } }

  after { FileUtils.remove_entry(bin) }

  describe "--with vscode" do
    let(:with) { "vscode" }

    it { is_expected.to eq(%w[code --wait c.yml]) }
  end

  describe "$VISUAL over $EDITOR" do
    let(:env) { { "VISUAL" => "vim -u NONE", "EDITOR" => "emacs" } }

    it { is_expected.to eq(%w[vim -u NONE c.yml]) }
  end

  describe "a quoted argument" do
    let(:env) { { "EDITOR" => "'my editor' --flag" } }

    it { is_expected.to eq(["my editor", "--flag", "c.yml"]) }
  end

  describe "nothing set" do
    let(:env) { {} }

    it { expect { argv }.to raise_error(Dot::Agent::UsageError, /pass --with/) }
  end
end
