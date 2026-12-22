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

  # CommonMark reads a list as nested only when it starts below the text of the
  # item above it: two columns in for a bullet, three for `1.`.
  describe "#markdown of lists below numbered items" do
    subject { explanation.markdown }

    let(:source) { ". one\n** below\n*** deeper\n. two\n\n----\n  * code\n----\n" }

    it { is_expected.to eq("1. one\n   * below\n     * deeper\n2. two\n\n```\n  * code\n```\n") }
  end

  # The document writes the commands of dota, some of which print Markdown.
  describe "#markdown of a code block that holds Markdown" do
    subject(:markdown) { explanation.markdown }

    let(:code) { "```\n1. one\n  * two\n```ruby\n  * three\n> >\n```\n  * four\n" }
    let(:source) { "----\n#{code}----\n\n. one\n** below\n" }

    it("changes nothing in it") { is_expected.to start_with("````\n#{code}````\n") }
    it("corrects the list after it") { is_expected.to end_with("\n1. one\n   * below\n") }
    it("prints it as it is") { expect(explanation.text(width: 60, color: false)).to start_with(code) }
  end

  describe "#markdown of a quote" do
    subject { explanation.markdown }

    let(:source) { "____\nBefore.\n\nAfter.\n\n----\n> >\n----\n____\n" }

    it("closes no quote within the quote") { is_expected.to start_with("> Before.\n>\n> After.\n") }
    it("keeps the code") { is_expected.to include("\n> ```\n> > >\n") }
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

  describe "lists" do
    subject(:text) { explanation.text(width: 24, color: false) }

    describe "nested bullets" do
      let(:source) { "* one bullet that wraps over\n** nested two that wraps too\n*** nested three\n* back\n" }

      it { is_expected.to eq(<<~TEXT) }
        ● one bullet that wraps
          over
          ● nested two that
            wraps too
            ● nested three
        ● back
      TEXT
    end

    describe "a numbered list with nested lists" do
      let(:source) { "#{". item\n" * 9}. tenth, which wraps over\n.. numbered below\n** bullet below that\n. last\n" }

      it { is_expected.to start_with("1. item\n2. item\n") }
      it { is_expected.to end_with(<<~TEXT) }
        10. tenth, which wraps
            over
            1. numbered below
               ● bullet below
                 that
        11. last
      TEXT
    end

    describe "a coloured one" do
      subject { explanation.text(width: 24, color: true) }

      let(:source) { ". first\n** second\n" }

      it { is_expected.to eq("\e[33m1.\e[0m first\n   \e[33m●\e[0m second\n") }
    end
  end

  describe "blocks inside a quote" do
    subject { explanation.text(width: 24, color: false) }

    describe "a list" do
      let(:source) { "____\nBefore.\n\n. a numbered item that wraps\n** below it\n____\n" }

      it { is_expected.to eq(<<~TEXT) }
        ┃  Before.
        ┃
        ┃  1. a numbered item
        ┃     that wraps
        ┃     ● below it
      TEXT
    end

    describe "a table" do
      let(:source) { "____\n|===\n| A | B\n\n| a | words that have to wrap\n|===\n____\n" }

      it { is_expected.to eq(<<~TEXT) }
        ┃  ┌───┬───────────────┐
        ┃  │ A │ B             │
        ┃  ├───┼───────────────┤
        ┃  │ a │ words that    │
        ┃  │   │ have to wrap  │
        ┃  └───┴───────────────┘
      TEXT
    end
  end

  # Neither can be broken without changing what it says or how it is copied.
  describe "a heading and a code block wider than the terminal" do
    subject { explanation.text(width: 24, color: false) }

    let(:source) { "== A heading that is wider than that\n\n----\na command --that is wider than that\n----\n" }

    it { is_expected.to include("A heading that is wider than that\n", "a command --that is wider than that\n") }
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
