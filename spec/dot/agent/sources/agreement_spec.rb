# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require_relative "../../../support/configuration_samples"

# The JSON schema and the installer's own checks say the same thing twice.
# check_spec.rb names the cases a person thought of; this one tries the rest.
RSpec.describe "the two validators of a configuration" do # rubocop:disable RSpec/DescribeClass
  let(:schema_path) { File.expand_path("../../../../resources/configuration.schema.json", __dir__) }
  let(:schema) { Dot::Agent::ConfigurationSchema.new(schema_path) }
  let(:schema_document) { JSON.parse(File.read(schema_path)) }
  let(:samples) { ConfigurationSamples.new(schema_document) }

  # @yield a check
  # @return [Symbol, String] :accepted, :refused, or what it raised that is no answer
  def verdict
    yield ? :accepted : :refused
  rescue Dot::Agent::ConfigError
    :refused
  rescue StandardError => e
    "#{e.class}: #{e.message}"
  end

  describe "on thousands of configurations made from the schema" do
    let(:verdicts) do
      samples.each.map { |sample| [sample, verdict { schema.violations(sample).empty? }, verdict { Dot::Agent::Sources.validate(sample) }] }
    end
    let(:disagreements) { verdicts.reject { |_, by_schema, by_installer| by_schema == by_installer && by_schema.is_a?(Symbol) } }

    it "gives the same verdict" do
      expect(disagreements.first(10)).to be_empty
      expect(verdicts.map { it[1] }.tally).to match(accepted: be > 1000, refused: be > 1000)
    end
  end

  # The samples take their keys from the schema, so one that only Ruby knows would never be tried.
  describe "the keys each of them knows" do
    let(:words) { Dot::Agent::Sources::Vocabulary }
    let(:hook_words) { Dot::Agent::Hooks::Vocabulary }

    it { expect(samples.keys("tool")).to match_array(words::TOOL_KEYS) }
    it { expect(samples.keys("source")).to match_array(words::SOURCE_KEYS) }
    it { expect(schema_document["properties"].keys).to match_array(words::TOP_LEVEL_KEYS) }
    it { expect(schema_document.dig("$defs", "hookGroups", "items", "properties").keys).to match_array(hook_words::GROUP_KEYS) }
    it { expect(samples.keys("toolHook")).to match_array(hook_words::TYPES.values.flat_map(&:keys) | hook_words::COMMON_KEYS) }
    it { expect(samples.keys("hook")).to match_array(samples.keys("toolHook") - ["if"]) }
  end

  it("knows a value that fits every key of the schema") { expect(samples.unfitted).to be_empty }

  describe "on a file" do
    let(:file) { File.join(Dir.mktmpdir("agreement-"), "configuration.yml") }

    after { FileUtils.rm_rf(File.dirname(file)) }

    { "an empty file" => ["", :refused],
      "a file with comments alone" => ["# agents:\n", :refused],
      "an empty document" => ["---\n", :refused],
      "a mapping with nothing in it" => ["{}\n", :accepted],
      "the word false" => ["false\n", :refused],
      "a number that is none" => ["agents: [.nan]\n", :refused],
      "a block somebody emptied" => ["agents:\nsources: []\n", :refused],
      "bytes that are no text" => ["agents: [{name: a, installer: !!binary \"/w==\"}]\n", :refused],
      "a date" => ["agents: [2026-12-21]\n", :refused],
      "a symbol" => ["agents: [:a]\n", :refused],
      "an alias" => ["agents: &a [{name: b}]\nexecutables: *a\n", :refused],
      "broken YAML" => ["agents: [\n", :refused] }.each do |label, (text, expected)|
      describe "such as #{label}" do
        before { File.write(file, text) }

        it("the schema's verdict") { expect(verdict { schema.errors(file).empty? }).to eq(expected) }
        it("the installer's verdict") { expect(verdict { Dot::Agent::Sources.validate_file(file) || true }).to eq(expected) }
      end
    end
  end

  describe "what a refusal says" do
    { { "agents" => [Float::NAN] } => /agents: entry 1 must be a mapping with a `name:`, got NaN/,
      { "executables" => nil } => /executables: must be a list, got nil; for none, leave it out or write `executables: \[\]`/,
      { "sources" => [ConfigurationSamples::SOURCES.first, "up"] } => /sources: entry 2 must be a mapping/,
      { "agents" => [{ "installer" => "x" }] } => /agents: an entry has no name/,
      { "agents" => [{ "name" => 5 }] } => /agents: name: must be a word/,
      { "agents" => [{ "name" => "a" }, { "name" => "a" }] } => /agents: a named more than once/,
      { "sources" => [ConfigurationSamples::SOURCES.first.merge("repo" => ["r"])] } => /s: repo: must be the address/,
      { "sources" => [ConfigurationSamples::SOURCES.first.merge("agents" => %w[a a])] } => /s: agents names a more than once/,
      { "sources" => [ConfigurationSamples::SOURCES[1].merge("adopt" => "skills")] } => /s: adopt: must be a list/ }.each do |document, message|
      it("names the place in #{document.keys.first}: #{message.source[0, 40]}") { expect { Dot::Agent::Sources.validate(document) }.to raise_error(Dot::Agent::ConfigError, message) }
    end
  end
end
