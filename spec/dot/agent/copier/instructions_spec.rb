# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Copier::Instructions do
  subject(:instructions) { described_class.new(generic:, additions:) }

  let(:dir) { Dir.mktmpdir("instructions") }
  let(:generic) { File.join(dir, "generic.md").tap { File.write(it, "# Generic\n\n## Tone\n\nterse\n") } }
  let(:additions) { File.join(dir, "additions.md") }

  after { FileUtils.remove_entry(dir) }

  its(:label) { is_expected.to eq("AGENTS.md") }
  its(:part) { is_expected.to eq(:agents_md) }
  its(:generated?) { is_expected.to be(false) }
  its(:directory?) { is_expected.to be(false) }
  its(:items) { is_expected.to eq([]) }
  its(:present?) { is_expected.to be(true) }

  describe "without profile additions" do
    its(:text) { is_expected.to eq("# Generic\n\n## Tone\n\nterse\n") }
    its(:overrides) { is_expected.to eq([]) }
    its(:origin) { is_expected.to eq(generic) }
  end

  describe "with profile additions" do
    before { File.write(additions, "# Mine\n\n## Tone\n\nwarm\n") }

    its(:text) { is_expected.to eq("# Generic\n\n# Mine\n\n## Tone\n\nwarm\n") }
    its(:overrides) { is_expected.to eq(%w[Tone]) }
    its(:origin) { is_expected.to eq("#{generic} + #{additions}") }
  end

  describe "without the generic file" do
    subject(:instructions) { described_class.new(generic: File.join(dir, "missing.md"), additions:) }

    its(:present?) { is_expected.to be(false) }
  end
end
