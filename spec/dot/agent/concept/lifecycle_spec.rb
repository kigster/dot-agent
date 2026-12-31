# frozen_string_literal: true

require_relative "../../../support/wcag_contrast"

RSpec.describe Dot::Agent::Concept::Lifecycle do
  include WcagContrast

  let(:swatches) { described_class::SWATCHES }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/home/alan") }
  let(:charts) { Dir.glob(File.join(paths.sdlc_diagrams, "*.mmd")).map { File.read(it) }.join }
  let(:drawn) { charts.scan(/\[ ([^\]]+) \]:::(\w+)/).uniq }

  # The script is standalone and exits when run, so its table is read as text.
  let(:script) { File.read(File.expand_path("../../../../exe/pr-review-labels", __dir__)) }
  let(:labels) { script[/LABELS = \[(.*?)\n  \]/m, 1].scan(/\["([^"]+)", "(\h{6})"/).to_h { |name, color| [name, "##{color.downcase}"] } }

  it "has every label of pr-review-labels, and the implementer's, in its colour on GitHub" do
    expect(swatches.drop(1).to_h { [it.label, it.box] }).to eq(labels.merge("review-addressed" => "#a2ff02"))
  end

  it("draws every label") { expect(swatches.drop(1).map { [it.label, it.name] } - drawn).to be_empty }

  it "draws each box in the colour of what it says" do
    labelled = swatches.drop(1).to_h { [it.label, it.name] }
    expect(drawn.reject { |text, kind| kind == labelled.fetch(text, kind == "completed" ? "completed" : "work") }).to be_empty
  end

  it "opens the charts of the review cycle, not those of the commands", :aggregate_failures do
    page = nil
    programs = instance_double(Dot::Agent::Concept::Programs)
    allow(programs).to receive(:open) { page = File.read(it) }
    Dir.mktmpdir do |scratch|
      Dot::Agent::Concept.sdlc(paths: Dot::Agent::Paths.default(env: {}, home: scratch), reporter: Dot::Agent::Reporter.new(err: StringIO.new), programs:, scratch:)
    end
    expect(swatches.drop(1).map(&:label).reject { page.include?("[ #{it} ]") }).to be_empty
    expect(page).to include("<code>/github-complete &lt;URL&gt;</code>", "one step further in the state diagram shown below")
    expect(page.scan(/<dt class="(\w+)">/).flatten).to eq(%w[approved passed])
  end

  it("can be read") { expect(swatches.map { contrast(it.text, it.box) }).to all(be >= 4.4) }
end
