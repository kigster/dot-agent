# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Editors do
  describe ".names" do
    subject { described_class.names }

    it { is_expected.to eq(%w[vscode cursor vim emacs jetbrains]) }
  end

  describe ".fetch" do
    subject(:editor) { described_class.fetch("vscode") }

    its(:binaries) { is_expected.to eq(%w[code]) }
    its(:flags) { is_expected.to eq(%w[--wait]) }

    describe "with an unknown name" do
      it { expect { described_class.fetch("nano") }.to raise_error(Dot::Agent::UsageError, /choose one of vscode/) }
    end
  end

  describe "Editor#command" do
    it { expect(described_class.fetch("vim").command("vim", "a.yml")).to eq(%w[vim a.yml]) }
    it { expect(described_class.fetch("cursor").command("cursor", "a.yml")).to eq(%w[cursor --wait a.yml]) }
  end

  describe "Editor#missing_message" do
    it { expect(described_class.fetch("vim").missing_message).to eq("`vim` is not on PATH") }
    it { expect(described_class.fetch("jetbrains").missing_message).to include("`rubymine`, `idea`, `webstorm`, `pycharm`") }
  end
end
