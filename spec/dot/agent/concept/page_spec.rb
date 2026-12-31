# frozen_string_literal: true

require_relative "../../../support/wcag_contrast"

RSpec.describe Dot::Agent::Concept::Page do
  include WcagContrast

  subject(:html) { described_class.new(template: paths.concept_page, flowcharts:, title: "How", swatches: Dot::Agent::Concept::Kinds.all.map(&:swatch)).html }

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:flowcharts) { [flowchart("First", "flowchart TD\n  a --> b\n"), flowchart("Second", "flowchart TD\n  c --> d\n")] }

  # @param title [String]
  # @param source [String]
  # @return [Dot::Agent::Concept::Flowchart]
  def flowchart(title, source) = Dot::Agent::Concept::Flowchart.new(title:, source:)

  it { is_expected.to start_with("<!DOCTYPE html>") }
  it { is_expected.not_to include("<%") }
  it("titles each chart, in order") { expect(html.scan(%r{<h2[^>]*>(.*?)</h2>}).flatten).to eq(%w[First Second]) }
  it("holds each source as text") { is_expected.to include("<pre>flowchart TD\n  a --&gt; b\n</pre>") }
  it("gives every element its own id") { expect(html.scan(/ id="([^"]+)"/).flatten.tally.values).to all(eq(1)) }

  it("has no box for what to type, unless told") { is_expected.not_to include('id="usage"') }

  it "puts what to type in a box above the charts, as text" do
    page = described_class.new(template: paths.concept_page, flowcharts:, title: "How", swatches: [], usage: { "/go <URL>" => "Goes & stops" }).html
    expect(page[%r{</h1>\n<table id="usage">.*?</table>}m]).to include("<code>/go &lt;URL&gt;</code></th><td>Goes &amp; stops</td>")
  end

  it "gives dota a colour of its own in headings and text, and not in a chart" do
    page = described_class.new(template: paths.concept_page, flowcharts: [flowchart("Use dota", "a[ dota list ]")], title: "How dota works", swatches: [], intro: "Run dota.").html
    word = '<span class="dota">dota</span>'
    expect(page).to include("<title>How dota works</title>", "<h1>How #{word} works</h1>", ">Use #{word}</h2>", "Run #{word}.</p>", "<pre>a[ dota list ]</pre>")
  end

  it("has no introduction, unless told") { is_expected.not_to include('id="intro"') }

  it "puts the introduction above the legend, as text" do
    page = described_class.new(template: paths.concept_page, flowcharts:, title: "How", swatches: [], intro: "It's <b>here</b>").html
    expect(page).to match(%r{<p id="intro" role="note"><svg.*?</svg>It&#39;s &lt;b&gt;here&lt;/b&gt;</p>\n<p id="status".*?<ul id="legend"}m)
  end

  describe "with a flowchart that holds HTML" do
    let(:hostile) { %(</pre><script>alert("1")</script>&amp;) }
    let(:flowcharts) { [flowchart(hostile, hostile)] }

    it { is_expected.not_to include("<script>alert") }

    it "escapes the title and the source" do
      expect(html.scan("&lt;/pre&gt;&lt;script&gt;alert(&quot;1&quot;)&lt;/script&gt;&amp;amp;").size).to eq(2)
    end
  end

  describe "what it loads" do
    let(:addresses) { html.scan(/(?:src|href)="([^"]+)"|url\(([^)]{1,40})/).flatten.compact }
    let(:script) { html[/<script\s[^>]*src=[^>]*>/m] }

    it("is one exact version of Mermaid, and a font of its own") do
      expect(addresses).to match([start_with("data:font/woff2;base64,"),
                                  match(%r{\Ahttps://cdn\.jsdelivr\.net/npm/mermaid@\d+\.\d+\.\d+/dist/mermaid\.min\.js\z})])
    end

    it("is refused when the file is not the one that was read") { expect(script).to match(%r{integrity="sha384-[A-Za-z0-9+/]{64}"}) }
    it("can be checked across origins") { expect(script).to include('crossorigin="anonymous"') }
    it("is reported when it does not load") { expect(script).to include("onerror=") }
  end

  describe "its font" do
    let(:font) { html[%r{data:font/woff2;base64,([A-Za-z0-9+/=]+)}, 1].unpack1("m") }

    it { expect(font).to start_with("wOF2") }
    it("comes with its licence") { is_expected.to include("SIL OPEN FONT LICENSE Version 1.1", "The Barlow Project Authors") }
  end

  # Each colour is one `light-dark()` pair; the boxes have one colour for both.
  describe "its colours" do
    let(:pairs) { html.scan(/^  --(\w+): light-dark\((#\h{6}), (#\h{6})\);/).to_h { |name, light, dark| [name, { light:, dark: }] } }
    let(:print) { html[/^@media print \{\n(.*?)^\}/m, 1] }

    it("follow the browser until the reader picks") do
      expect(html).to include('<meta name="color-scheme" content="light dark">', "color-scheme: light dark;",
                              ':root[data-theme="light"] { color-scheme: light; }', ':root[data-theme="dark"] { color-scheme: dark; }')
    end

    it("are the light ones on white on paper, whatever was picked, where the legend keeps its own") do
      expect(print).to include(":root, :root[data-theme] {\n    color-scheme: light;\n    --paper: #ffffff;", "#legend li, #explained dt { print-color-adjust: exact; }")
    end

    # Text needs 4.5 to 1; lines, box borders and the focus outline need 3.
    %i[light dark].product(%w[paper panel], { "ink" => 4.5, "quiet" => 4.5, "signal" => 4.5, "dota" => 4.5, "info" => 3, "edge" => 3 }.to_a).each do |mode, ground, (color, ratio)|
      it("meet WCAG AA in #{mode} mode: #{color} on #{ground}") do
        expect(contrast(pairs.fetch(color).fetch(mode), pairs.fetch(ground).fetch(mode))).to be >= ratio
      end
    end
  end

  it "explains some of the swatches below the legend, as text" do
    swatches = Dot::Agent::Concept::Lifecycle::SWATCHES
    page = described_class.new(template: paths.concept_page, flowcharts:, title: "How", swatches:, explained: { "passed" => "Good & done" }).html
    expect(page).to match(%r{</ul>\n<dl id="explained">\n<div><dt class="passed">review-passed</dt><dd>Good &amp; done</dd></div>\n</dl>})
  end

  it("explains nothing, unless told") { is_expected.not_to include('id="explained"') }

  describe "a label" do
    subject(:html) { described_class.new(template: paths.concept_page, flowcharts:, title: "How", swatches: Dot::Agent::Concept::Lifecycle::SWATCHES).html }

    it "is a pill with a soft shadow, and something to do is not" do
      pills = html.scan(/^\.(\w+) \{ --round: 2rem; --lift: 0 0 0\.375rem var\(--shadow\); \}$/).flatten
      expect(pills).to eq(Dot::Agent::Concept::Lifecycle::SWATCHES.map(&:name) - ["work"])
    end
  end

  # An SVG rectangle takes `rx` and `ry`; `border-radius` does nothing to it.
  describe "its boxes" do
    # @param selector [String]
    # @return [Array<String>] the properties that round it
    def rounding(selector) = html[/^#{Regexp.escape(selector)} \{(.*?)\}/m, 1].scan(/(border-radius|rx|ry): (?:var\(--round, )?var\(--radius\)\)?;/).flatten

    it("have one small radius, unless they are pills") { expect(html.scan(/--radius: ([^;]+);/).flatten).to eq(["6px"]) }
    it("use it in every flowchart") { expect(rounding(".drawing .node rect")).to eq(%w[rx ry]) }

    it("use it in the legend") { expect(rounding("#legend li")).to eq(["border-radius"]) }
  end

  describe "the chart headings" do
    it("are yellow in the dark, as on the terminal") do
      expect(html[/^h2 \{(.*?)^\}/m, 1]).to include("color: var(--signal);")
      expect(html).to match(/--signal: light-dark\(#\h{6}, #{Dot::Agent::Concept::Theme::COLORS.fetch(:signal)}\);/o)
    end

    it("go to paper on the page of their chart") { is_expected.to match(/^@media print {\n(?:(?!^}).*\n)*?  section { break-inside: avoid; }$/) }
  end

  describe "the kinds of boxes" do
    let(:kinds) { Dot::Agent::Concept::Kinds.all }

    it("have the names of the terminal's legend") do
      expect(html.scan(%r{<li class="(\w+)">([^<]+)</li>})).to eq(kinds.map { [it.name.to_s, it.label] })
    end

    it("have the terminal's colours, in one rule") do
      expect(html.scan(/^\.(\w+) \{ --box: (\S+); --text: (\S+); \}$/))
        .to eq(kinds.map { [it.name.to_s, it.background.hex, it.foreground.hex] })
    end
  end
end
