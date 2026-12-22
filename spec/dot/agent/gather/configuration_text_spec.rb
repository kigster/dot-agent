# frozen_string_literal: true

require "yaml"

# The configuration is somebody's own file: whatever is added, every line they wrote stays.
RSpec.describe Dot::Agent::Gather::ConfigurationText do
  subject(:added) { described_class.new(text).add_sources(entries) }

  let(:entries) { [{ "name" => "vendor-skills", "type" => "skills", "local" => "src/vendor/skills" }] }
  let(:lines) { "# Copied into the profile by `dota local gather`.\n- name: vendor-skills\n  type: skills\n  local: src/vendor/skills\n" }

  # @param column [Integer]
  # @return [String] what is added, indented
  def indented(column) = lines.gsub(/^/, " " * column)

  # @param text [String]
  # @return [String, Exception]
  def attempt(text)
    described_class.new(text).add_sources(entries)
  rescue Dot::Agent::ConfigError => e
    e
  end

  describe "the shipped configuration" do
    let(:text) { File.read(Dot::Agent::Paths.default(env: {}).example_config) }

    # What follows the list, a comment about hooks, stays below what is added.
    it("adds at the end of the list and changes nothing else") { expect(added.sub("\n#{indented(2)}", "")).to eq(text) }
  end

  {
    "a list with something after it" =>
      ["sources:\n  - name: a # mine\n    repo: x\n\n# Tools\nagents: []\n", ->(new) { "sources:\n  - name: a # mine\n    repo: x\n\n#{new}\n# Tools\nagents: []\n" }, 2],
    "a comment about the last entry" =>
      ["sources:\n  - name: a\n    #  exclude: /x/\n  # - name: b\n", ->(new) { "sources:\n  - name: a\n    #  exclude: /x/\n\n#{new}  # - name: b\n" }, 2],
    "a list that is not indented" => ["sources:\n- name: a\nagents: []\n", ->(new) { "sources:\n- name: a\n\n#{new}agents: []\n" }, 0],
    "a last line without an end" => ["sources:\n  - name: a", ->(new) { "sources:\n  - name: a\n\n#{new}" }, 2],
    "a last value in several lines" =>
      ["sources:\n  - name: a\n    install: |\n      one\n      # not a comment\n\nagents: []\n",
       ->(new) { "sources:\n  - name: a\n    install: |\n      one\n      # not a comment\n\n#{new}\nagents: []\n" }, 2],
    "a last value in brackets" => ["sources:\n  - name: a\n    agents: [b,\n      c]\n", ->(new) { "sources:\n  - name: a\n    agents: [b,\n      c]\n\n#{new}" }, 2],
    "an empty list" => ["sources: [] # none yet\nagents: []\n", ->(new) { "sources: # none yet\n#{new}agents: []\n" }, 2],
    "a null list" => ["agents: []\nsources: ~\n", ->(new) { "agents: []\nsources:\n#{new}" }, 2],
    "nothing after the key" => ["sources:\nagents: []\n", ->(new) { "sources:\n#{new}agents: []\n" }, 2],
    "no list" => ["# mine\nagents: []\n", ->(new) { "# mine\nagents: []\n\nsources:\n#{new}" }, 2]
  }.each do |what, (text, expected, column)|
    describe what do
      let(:text) { text }

      it("keeps every line") { expect(added).to eq(expected.call(indented(column))) }
    end
  end

  {
    "a list in brackets" => "sources: [{name: a}] # mine\n",
    "a list in brackets with a last comma" => "sources: [\n  {name: a}, # mine\n]\n",
    "a document in brackets" => "{agents: [], sources: []}\n"
  }.each do |what, text|
    describe what do
      let(:text) { text }

      it("adds inside the brackets") { expect(YAML.safe_load(added)["sources"]).to eq(YAML.safe_load(text)["sources"] + entries) }
      it("keeps the comment") { expect(added.scan("# mine")).to eq(text.scan("# mine")) }
    end
  end

  describe "Windows line endings" do
    let(:text) { "sources:\r\n  - name: a\r\n" }

    it("uses them too") { expect(added.lines).to all(end_with("\r\n")) }
  end

  describe "words outside ASCII" do
    let(:text) { "agents: [{name: é}]\nsources: [{name: ünï}] # ø\n" }

    it("puts the entry in the right column") { expect(YAML.safe_load(added)["sources"].map { it["name"] }).to eq(%w[ünï vendor-skills]) }
  end

  ["sources: [\n  # keep me\n]\n", "sources:\n  - name: a\n...\n# after\n", "agents: []\n...\n"].each do |odd|
    it "adds nothing wrong to #{odd.inspect}" do
      result = attempt(odd)
      kept = result.is_a?(Exception) ? result.message.include?("local: src/vendor/skills") : odd.lines.all? { result.include?(it.chomp) }
      expect(kept).to be(true)
    end
  end
end
