# frozen_string_literal: true

require "tmpdir"

RSpec.describe Dot::Agent::Concept::Explanation do
  subject(:explanation) { described_class.new(file) }

  let(:directory) { Dir.mktmpdir("explanation-") }
  let(:file) { File.join(directory, "source.adoc").tap { File.write(it, source) } }
  let(:source) do
    <<~ADOC
      = Title

      == Section

      === Detail

      Some *strong*, some _soft_ and some `code` words that go on until the line has to wrap, `more code`, and then
      a second source line.

      * a list item long enough to need a second line when the text is only sixty columns wide

      ----
      first command
      second command
      ----

      NOTE: a remark long enough to need a second line when the text is only sixty columns wide.

      See https://example.com[the page].
    ADOC
  end

  after { FileUtils.remove_entry(directory) }

  describe "#markdown" do
    subject(:markdown) { explanation.markdown }

    it { is_expected.to start_with("# Title\n") }
    it { is_expected.to include("## Section", "**strong**", "[the page](https://example.com)") }
    it("has no front matter") { is_expected.not_to include("---") }
  end

  describe "#text without colour" do
    subject(:text) { explanation.text(width: 60, color: false) }

    it { is_expected.not_to include("\e[") }
    it { expect(text.lines(chomp: true).map(&:length).max).to be_between(50, 60) }
    it("indents the rest of a list item") { is_expected.to match(/^● a list item .*\n  \S/) }
    it("marks every line of a quote") { is_expected.to match(/^┃  Note: .*\n┃  \S/) }
    it("keeps the lines of a code block") { is_expected.to include("\nfirst command\nsecond command\n\n") }
    it("leaves no trailing spaces") { is_expected.not_to match(/ $/) }
  end

  # Lines are 95 columns here, and the source breaks after "then".
  describe "#text of a paragraph broken in the source" do
    subject { explanation.text(width: 95, color: false) }

    it { is_expected.to include("then a second source line") }
  end

  describe "#text of a table" do
    let(:source) do
      <<~ADOC
        |===
        | Command | What it does

        | `dota install` | Installs *everything* the profile lists, then links it, which takes more than one line here.
        |===
      ADOC
    end

    [true, false].each do |color|
      describe "with color: #{color}" do
        subject(:lines) { explanation.text(width: 60, color:).gsub(/\e\[[\d;]*m/, "").lines(chomp: true) }

        it { expect(lines.map(&:length).max).to be_between(40, 60) }
        it { expect(lines).to include(match(/│ dota install\s+│ Installs everything/)) }
      end
    end
  end

  describe "#text with colour" do
    subject(:text) { explanation.text(width: 95, color: true) }

    let(:bare) { text.gsub(/\e\[[\d;]*m/, "") }

    it("breaks lines where plain text does") { expect(bare).to eq(explanation.text(width: 95, color: false)) }

    it("paints h1") { is_expected.to match(/\e\[35;1;4mTitle\e\[0m/) }
    it("paints h2") { is_expected.to include("\e[36;1mSection\e[0m") }
    it("paints h3") { is_expected.to include("\e[32;1mDetail\e[0m") }
    it("paints strong text") { is_expected.to include("\e[33;1mstrong\e[0m") }
    it("paints emphasis") { is_expected.to include("\e[33;3msoft\e[0m") }
    it("paints code") { is_expected.to include("\e[32mcode\e[0m") }
    it("paints each line of a code block") { is_expected.to include("\e[32mfirst\e[0m \e[32mcommand\e[0m\n\e[32msecond\e[0m \e[32mcommand\e[0m\n") }
    it("paints links") { is_expected.to include("\e[34;4mhttps://example.com\e[0m") }
    it("paints the bar of a quote") { is_expected.to include("\e[90m┃\e[0m") }
  end

  describe "#write_pdf" do
    let(:pdf) { File.join(directory, "out", "explanation.pdf") }

    before do
      FileUtils.mkdir_p(File.dirname(pdf))
      explanation.write_pdf(pdf)
    end

    it { expect(File.binread(pdf)).to start_with("%PDF-") }
  end
end
