# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::ToolNotes do
  subject(:rewritten) { described_class.new(topics:).call(text, configuration) }

  let(:topics) do
    Dot::Agent::Configure::Topics.new("executables" => { "lint" => { "purpose" => "checks", "instructions" => "Run `lint` first." },
                                                         "quiet" => { "purpose" => "says nothing" } })
  end
  let(:configuration) { { "executables" => [{ "name" => "lint" }, { "name" => "quiet" }] } }
  let(:text) { "# Mine\n\nMy rules.\n" }

  describe "a file without the section" do
    it { is_expected.to eq("# Mine\n\nMy rules.\n\n## Tools this profile installs\n\n- Run `lint` first.\n") }
  end

  describe "an empty file" do
    let(:text) { "" }

    it { is_expected.to eq("## Tools this profile installs\n\n- Run `lint` first.\n") }
  end

  describe "a file with the section in the middle" do
    let(:text) { "# Mine\n\n## Tools this profile installs\n\n- old line\n\n## Later\n\nKept.\n" }

    it { is_expected.to eq("# Mine\n\n## Tools this profile installs\n\n- Run `lint` first.\n\n## Later\n\nKept.\n") }
  end

  describe "a file with the section, and no executable with instructions" do
    let(:configuration) { { "executables" => [] } }
    let(:text) { "# Mine\n\n## Tools this profile installs\n\n- old line\n\n## Later\n\nKept.\n" }

    it { is_expected.to eq("# Mine\n\n## Later\n\nKept.\n") }
  end

  describe "a file with the section last, and nothing to say" do
    let(:configuration) { {} }
    let(:text) { "# Mine\n\n## Tools this profile installs\n\n### A note of mine\n\n- old line\n" }

    it { is_expected.to eq("# Mine\n") }
  end
end
