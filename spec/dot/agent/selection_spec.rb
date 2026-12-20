# frozen_string_literal: true

RSpec.describe Dot::Agent::Selection do
  subject(:selection) { described_class.from_flags(flags) }

  let(:flags) { {} }

  describe "when no selector is given" do
    it { is_expected.to be_everything }
    it { is_expected.to include(:skills, :plugins, :agents_md, :core) }
    its(:to_s) { is_expected.to eq("everything") }
  end

  describe "when every selector is absent rather than off" do
    let(:flags) { { skills: nil, plugins: nil, agents_md: nil } }

    it { is_expected.to be_everything }
  end

  describe "when one part is selected" do
    let(:flags) { { agents_md: true } }

    it { is_expected.not_to be_everything }
    it { is_expected.to include(:agents_md) }
    it { is_expected.not_to include(:skills) }
    it { is_expected.not_to include(:plugins) }
    it { is_expected.not_to include(:core) }
    its(:to_s) { is_expected.to eq("only --agents-md") }
  end

  describe "when two parts are selected" do
    let(:flags) { { skills: true, agents_md: true } }

    it { is_expected.to include(:skills, :agents_md) }
    it { is_expected.not_to include(:plugins) }
    its(:to_s) { is_expected.to eq("only --skills --agents-md") }
  end

  describe "when one part is left out" do
    let(:flags) { { skills: false } }

    it { is_expected.not_to be_everything }
    it { is_expected.not_to include(:skills) }
    it { is_expected.to include(:plugins, :agents_md, :core) }
    its(:to_s) { is_expected.to eq("everything except --skills") }
  end

  describe "when two parts are left out" do
    let(:flags) { { plugins: false, agents_md: false } }

    it { is_expected.to include(:skills, :core) }
    it { is_expected.not_to include(:agents_md) }
  end

  describe "when selecting and leaving out are mixed" do
    let(:flags) { { skills: true, plugins: false } }

    it { expect { selection }.to raise_error(described_class::Conflict, /--skills.*--no-plugins/) }
    it { expect(described_class::Conflict.new.exit_code).to eq(2) }
    it { expect(described_class::Conflict.new).to be_a(Dot::Agent::UsageError) }
  end

  describe "#any?" do
    subject { described_class.only(:agents_md) }

    it { is_expected.to be_any(:agents_md, :skills) }
    it { is_expected.not_to be_any(:core, :skills, :plugins) }
  end

  describe "#environment?" do
    it { expect(described_class.only(:agents_md)).not_to be_environment }
    it { expect(described_class.only(:agents_md, :plugins)).to be_environment }
    it { expect(described_class.except(:skills, :plugins)).to be_environment }
  end

  describe ".only" do
    subject(:selection) { described_class.only(*parts) }

    let(:parts) { %w[skills plugins] }

    it { is_expected.to include(:skills, :plugins) }

    describe "when a part is unknown" do
      let(:parts) { %i[agents] }

      it { expect { selection }.to raise_error(Dot::Agent::UsageError, "cannot select agents") }
    end

    describe "when it names the core" do
      let(:parts) { %i[core] }

      it { expect { selection }.to raise_error(Dot::Agent::UsageError, "cannot select core") }
    end
  end

  describe ".except" do
    subject { described_class.except(:skills) }

    it { is_expected.not_to include(:skills) }
    it { is_expected.to include(:core) }
  end
end
