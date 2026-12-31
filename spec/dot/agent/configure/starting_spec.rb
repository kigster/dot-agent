# frozen_string_literal: true

require "yaml"

# The starting configurations the gem ships, read as they are on disk: each
# passes both validators, and what it names exists. Nothing here uses the
# network, so a source is checked by its address only.
RSpec.describe Dot::Agent::Configure::Starting do
  subject(:starting) { described_class.new(directory: paths.starting_configurations, topics:) }

  let(:paths) { Dot::Agent::Paths.default(env: {}, home: "/work") }
  let(:topics) { Dot::Agent::Configure::Topics.load(paths.topics) }
  let(:complete) { YAML.safe_load_file(paths.example_config) }
  let(:gem_skills) { Dot::Agent::Configure::Blocks.skills_in(paths.skills_source) }

  it("has one file per name, and no other") { expect(Dir.children(paths.starting_configurations)).to match_array(described_class::NAMES.map { "#{it}.yml" }) }
  it("installs something different with each") { expect(described_class::NAMES.map { starting.call([it]) }.uniq.size).to eq(described_class::NAMES.size) }

  described_class::NAMES.each do |name|
    describe name do
      subject(:configuration) { starting.call([name]) }

      let(:text) { File.read(File.join(paths.starting_configurations, "#{name}.yml")) }
      let(:sources) { configuration.fetch("sources") }
      let(:bundled) { Dot::Agent::Sources::Source.from_yaml(sources.find { it["bundled"] }) }
      let(:named_skills) { bundled_filter.scan(/[a-z][a-z-]+/) }
      let(:bundled_filter) { sources.find { it["bundled"] }.fetch("include_skills").delete_prefix("/\\A").delete_suffix("\\z/") }

      it("passes the schema") { expect(Dot::Agent::ConfigurationSchema.new(paths.config_schema).violations(configuration)).to be_empty }
      it("passes the installer's checks") { expect { Dot::Agent::Sources.validate(configuration) }.not_to raise_error }
      it("selects only skills the gem has, all of them") { expect(gem_skills.select { bundled.wants?("skills", it) }).to match_array(named_skills) }
      it("installs each agent as the topics file says") { expect(configuration.fetch("agents")).to eq(configuration.fetch("agents").map { topics.agent(it.fetch("name")) }) }
      it("clones over HTTPS, which needs no key") { expect(sources.filter_map { it["repo"] }).to all(start_with("https://github.com/")) }
      it("cites a page for every installer") { expect(text.scan(%r{#.*https://\S+\n  - name: \S+\n    exists:}).size).to eq(text.scan("installer:").size) }
      it("installs the profile's own skills") { expect(sources.map { it["local"] }).to include("src/skills") }
      it("holds no home directory or address of a person") { expect(text).not_to match(%r{/Users/|/home/|\S+@\S+\.\w+}) }
    end
  end

  describe "any two of them, and all of them" do
    let(:combinations) { described_class::NAMES.combination(2).to_a + [described_class::NAMES] }
    let(:schema) { Dot::Agent::ConfigurationSchema.new(paths.config_schema) }

    # @param source [Hash]
    # @return [Array<Array>] the source without its filter, with each name that the filter lists
    def wanted(source)
      names = source.fetch("include_skills", "everything").delete_prefix("/\\A").delete_suffix("\\z/")
      names = names.sub(/golang-\((.*)\)/) { Regexp.last_match(1).split("|").map { |topic| "golang-#{topic}" }.join("|") }
      names.scan(/[\w-]+/).map { [source.except("include_skills"), it] }
    end

    # @param names [Array<String>]
    # @return [Array<Array>] each gem skill they install, and each source, agent and executable
    def installed(names)
      document = starting.call(names)
      bundled = Dot::Agent::Sources::Source.from_yaml(document["sources"].find { it["bundled"] })
      gem_skills.select { bundled.wants?("skills", it) }.map { ["skill", it] } +
        %w[agents executables].flat_map { |list| document[list].map { [list, it] } } + document["sources"].flat_map { wanted(it) }
    end

    it "are valid together, and install what each of them does, once", :aggregate_failures do
      combinations.each do |names|
        configuration = starting.call(names)
        expect(schema.violations(configuration)).to be_empty
        expect { Dot::Agent::Sources.validate(configuration) }.not_to raise_error
        expect(installed(names)).to match_array(names.flat_map { installed([it]) }.uniq)
      end
    end
  end

  describe "#call with agents" do
    subject { starting.call(%w[ruby], agents: %w[codex]).fetch("agents") }

    it { is_expected.to eq([topics.agent("codex")]) }
  end

  describe "#call with no agents, over a configuration that names one" do
    subject { starting.call(%w[codex], agents: []).fetch("agents") }

    it { is_expected.to eq([]) }
  end
end
