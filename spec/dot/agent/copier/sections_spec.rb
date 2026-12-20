# frozen_string_literal: true

RSpec.describe Dot::Agent::Copier::Sections do
  subject(:merged) { described_class.merge(base, additions) }

  let(:base) { "# Generic\n\nintro\n\n## Tone\n\nterse\n\n### Detail\n\nsmall\n\n## Tests\n\nalways\n" }
  let(:text) { merged.first }
  let(:replaced) { merged.last }

  describe "additions with headings of their own" do
    let(:additions) { "# Personal\n\n## Pets\n\ncats\n" }

    it { expect(text).to eq("#{base.rstrip}\n\n#{additions.strip}\n") }
    it { expect(replaced).to eq([]) }
  end

  describe "additions that repeat a heading" do
    let(:additions) { "## Tone\n\nwarm\n" }

    it { expect(text).to eq("# Generic\n\nintro\n\n## Tests\n\nalways\n\n## Tone\n\nwarm\n") }
    it("removes the subsections too") { expect(text).not_to include("Detail", "terse") }
    it { expect(replaced).to eq(%w[Tone]) }
  end

  describe "additions that repeat the last heading" do
    let(:additions) { "## Tests\n\nsometimes\n" }

    it { expect(text).to eq("# Generic\n\nintro\n\n## Tone\n\nterse\n\n### Detail\n\nsmall\n\n## Tests\n\nsometimes\n") }
  end

  describe "a heading inside a fenced block" do
    let(:base) { "# Generic\n\n```markdown\n## Tone\n```\n\n## Tone\n\nterse\n" }
    let(:additions) { "## Tone\n\nwarm\n" }

    it("is text, not a heading") { expect(text).to eq("# Generic\n\n```markdown\n## Tone\n```\n\n## Tone\n\nwarm\n") }
  end

  # A fence closes only on its own character, at least as long as it opened.
  describe "a tilde fence holding a backtick line" do
    let(:base) { "# Generic\n\n~~~\n```\n## Tone\n~~~\n\n## Tone\n\nterse\n" }
    let(:additions) { "## Tone\n\nwarm\n" }

    it { expect(text).to eq("# Generic\n\n~~~\n```\n## Tone\n~~~\n\n## Tone\n\nwarm\n") }
  end

  describe "a longer fence holding a shorter one" do
    let(:base) { "# Generic\n\n````\n```\n## Tone\n```\n````\n\n## Tone\n\nterse\n" }
    let(:additions) { "## Tone\n\nwarm\n" }

    it { expect(text).to eq("# Generic\n\n````\n```\n## Tone\n```\n````\n\n## Tone\n\nwarm\n") }
  end

  # The title of a whole document is not a section: a profile whose H1
  # matches the generic one adds to it rather than replacing all of it.
  describe "additions with the generic document's own title" do
    let(:additions) { "# Generic\n\n## Pets\n\ncats\n" }

    it { expect(text).to start_with(base.rstrip) }
    it { expect(replaced).to eq([]) }
  end

  describe "additions that repeat a title at another level" do
    let(:additions) { "### Tone\n\nwarm\n" }

    it { expect(text).to include("terse") }
    it { expect(replaced).to eq([]) }
  end

  describe "a heading with closing hashes" do
    let(:additions) { "## Tone ##\n\nwarm\n" }

    it { expect(replaced).to eq(%w[Tone]) }
  end

  describe "empty additions" do
    let(:additions) { "" }

    it { expect(text).to eq(base) }
  end
end
