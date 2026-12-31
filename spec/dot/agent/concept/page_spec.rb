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

  it("has no introduction, unless told") { is_expected.not_to include('id="intro"') }

  it "puts the introduction above the legend, as text" do
    page = described_class.new(template: paths.concept_page, flowcharts:, title: "How", swatches: [], intro: "It's <b>here</b>").html
    expect(page).to match(%r{<p id="intro">It&#39;s &lt;b&gt;here&lt;/b&gt;</p>\n<p id="status".*?<ul id="legend"}m)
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

  # The rules for the screen, and those `@media print` puts over them.
  describe "its colours" do
    let(:print) { html[/^@media print \{\n(.*?)^\}/m, 1] }
    let(:screen) { html.sub(print, "") }

    # @param rules [String]
    # @return [Hash{String => String}] name => "#rrggbb"
    def colors(rules) = rules.scan(/--(paper|panel|ink|quiet|edge): (#\h{6});/).to_h

    it("are dark, and one set") do
      expect(screen.scan(/--(?:paper|panel): (#\h{6});/).flatten).to eq(["#10201f", "#172b2b"])
    end

    it("follow no preference of the browser") { is_expected.not_to match(/prefers-color-scheme|light-dark\(/) }

    it("tell the browser that its own parts are dark too") do
      expect(screen.scan(/color-scheme(?:: |" content=")([^;"]+)/).flatten).to eq(%w[dark dark])
    end

    it("turn to dark ink on white on paper, where headings and legend keep their own background") do
      expect(colors(print)).to include("paper" => "#ffffff", "panel" => "#ffffff")
      expect(print).to include("color-scheme: light;", "h2, #legend li { print-color-adjust: exact; }")
    end

    # Text needs 4.5 to 1; lines, box borders and the focus outline need 3.
    { "the screen" => :screen, "paper" => :print }.each do |medium, rules|
      %w[paper panel].product({ "ink" => 4.5, "quiet" => 4.5, "edge" => 3 }.to_a).each do |ground, (color, ratio)|
        it("meet WCAG AA on #{medium}: #{color} on #{ground}") do
          set = colors(public_send(rules))
          expect(contrast(set.fetch(color), set.fetch(ground))).to be >= ratio
        end
      end
    end
  end

  # An SVG rectangle takes `rx` and `ry`; `border-radius` does nothing to it.
  describe "its boxes" do
    # @param selector [String]
    # @return [Array<String>] the properties that round it
    def rounding(selector) = html[/^#{Regexp.escape(selector)} \{(.*?)\}/m, 1].scan(/(border-radius|rx|ry): var\(--radius\);/).flatten

    it("have one small radius") { expect(html.scan(/--radius: ([^;]+);/).flatten).to eq(["6px"]) }
    it("use it in every flowchart") { expect(rounding(".drawing .node rect")).to eq(%w[rx ry]) }

    ["#legend li", ".drawing, pre"].each do |selector|
      it("use it for #{selector}") { expect(rounding(selector)).to eq(["border-radius"]) }
    end
  end

  describe "the chart headings" do
    let(:rule) { html[/^h2 \{(.*?)^\}/m, 1] }
    let(:colors) { rule.scan(/^  (?:background|color): (#\h{6});$/).flatten }

    it("are capitals, by style alone") { expect(rule).to include("text-transform: uppercase;") }
    it("are yellow on a dark band of their own") { expect(colors).to eq(["#1d3136", "#ffd91a"]) }
    it("meet WCAG AA") { expect(contrast(*colors)).to be >= 4.5 }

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
