# frozen_string_literal: true

require "json"

# Configurations to put to both validators, thousands of them and the same ones
# on every run. The keys are read from the JSON schema, so a key added there is
# tried without anyone thinking of it. Each sample starts from an entry that is
# valid and changes one or two things in it.
class ConfigurationSamples
  # What a person, a bad edit or YAML itself may put under any key.
  VALUES = [
    nil, true, false, 0, -1, 1, 5.0, 1.5, 86_401, 1e30, Float::NAN, Float::INFINITY,
    "", " ", "\n", "\u00a0", "\u2028", "\ufeff", "\u0000", "\xFF".b, "é".b, "a".b, "a", " a ", "a b", "a\n", "a\nb", "a\u0000", "a\u0085", "a\u007f", "é", "A",
    "a/b", "../a", ".", "a/..", "src/a", "src/../a", "src/a\n", "src/hooks/a", "/a", "a\\b", "manifest.json", "Manifest.JSON", "copying.json",
    "/a/", "/a/i", "/a/q", "//", "(", "/(/", "\\p{Nope}", "*", "a|*", "\\Aa", "Bash|Edit", "Edit, Write", "^(?!a)",
    "skills", "plugin", "plugins", "command", "framework", "http", "mcp_tool", "prompt", "agent", "bash", "powershell", "block", "continue",
    [], [nil], [1], [true], [Float::NAN], [""], [" a"], ["a b"], ["a"], %w[a a], %w[a A], ["skills"], %w[skills plugins], %w[skills skills], [["a"]], [{}], ["\xFF".b],
    {}, { "a" => "b" }, { "a" => 1 }, { "a" => Float::NAN }, { "a" => { "b" => [Float::INFINITY] } }, { 1 => "b" }, { "a" => { 1 => "b" } }, { nil => 1 }, { "\xFF".b => 1 }, { "name" => "a" }
  ].freeze

  # Keys no JSON file has, and one that is a typo.
  ODD_KEYS = [1, true, nil, "bogus", "\xFF".b].freeze

  # One valid entry for every way a block can be used.
  TOOLS = [{ "name" => "a" }].freeze
  SOURCES = [
    { "name" => "s", "type" => "skills", "repo" => "r" }, { "name" => "s", "type" => "plugins", "repo" => "r" },
    { "name" => "s", "type" => "command", "install" => "i" }, { "name" => "s", "type" => "framework", "install" => "i" },
    { "name" => "s", "type" => "skills", "bundled" => true }, { "name" => "s", "type" => "plugin", "local" => "src/a" }
  ].freeze
  HANDLERS = [
    { "type" => "command", "command" => "c" }, { "type" => "command", "script" => "src/hooks/a" }, { "type" => "http", "url" => "u" },
    { "type" => "mcp_tool", "server" => "s", "tool" => "t" }, { "type" => "prompt", "prompt" => "p" }, { "type" => "agent", "prompt" => "p" }
  ].freeze

  # A value each key takes somewhere, for adding keys to an entry that lacks them.
  FITTING = {
    "name" => "b", "type" => "plugins", "installer" => "i", "exists" => "e", "update" => "u", "repo" => "r", "install" => "i", "bundled" => true,
    "local" => "src/b", "path" => "p", "adopt" => ["skills"], "include_skills" => "/a/", "exclude_skills" => "b", "include_plugins" => "a",
    "exclude_plugins" => "/b/i", "agents" => ["a"], "exclude_agents" => ["b"], "command" => "c", "script" => "src/hooks/b", "args" => ["-x", ""],
    "async" => true, "asyncRewake" => false, "shell" => "bash", "onFailure" => "block", "commandWindows" => "w", "additionalContextLimit" => 0,
    "url" => "u", "headers" => { "A" => "b" }, "allowedEnvVars" => ["A"], "server" => "s", "tool" => "t", "input" => { "a" => [1, nil] },
    "prompt" => "p", "model" => "m", "if" => "Bash(git *)", "timeout" => 5, "statusMessage" => "m", "matcher" => "Bash", "hooks" => [HANDLERS.first]
  }.freeze

  # @param schema [Hash] the parsed JSON schema
  def initialize(schema)
    @schema = schema
  end

  # @return [Array<String>] keys the schema has and {FITTING} does not, which {#each} would then try with fewer values
  def unfitted = (%w[tool source toolHook hook].flat_map { keys(it) } + %w[matcher hooks]).uniq - FITTING.keys

  # @param definition [String] a name under `$defs`
  # @return [Array<String>] every key the object may have in some branch of it
  def keys(definition) = collect(schema.dig("$defs", definition)).uniq

  # @yieldparam configuration [Object]
  # @return [Enumerator] without a block
  def each(&)
    return enum_for(:each) unless block_given?

    whole(&)
    twins(&)
    %w[agents executables].each { |block| entries(TOOLS, keys("tool")) { yield({ block => [it] }) } }
    entries(SOURCES, keys("source")) { yield({ "sources" => [it] }) }
    { "PreToolUse" => "toolHook", "Stop" => "hook" }.each do |event, definition|
      entries(HANDLERS, keys(definition)) { yield({ "hooks" => { event => [{ "hooks" => [it] }] } }) }
      entries([{ "hooks" => [HANDLERS.first] }], %w[matcher hooks]) { yield({ "hooks" => { event => [it] } }) }
    end
  end

  private

  # @return [Hash]
  attr_reader :schema

  # The file, its blocks, and the events.
  #
  # @return [void]
  def whole
    VALUES.each do |value|
      yield value
      [*schema["properties"].keys, *ODD_KEYS].each { |key| [value, [value]].each { |held| yield({ key => held }) } }
      yield({ "hooks" => { "Stop" => value } })
      yield({ "hooks" => { value => FITTING["hooks"] } })
    end
    schema.dig("properties", "hooks", "properties").each_key do |event|
      [{}, FITTING.slice("if")].each { |filter| yield({ "hooks" => { event => [{ "hooks" => [HANDLERS.first.merge(filter)] }] } }) }
    end
  end

  # Entries that are fine alone and not beside each other.
  #
  # @return [void]
  def twins
    %w[a A b].each do |name|
      %w[agents executables].each { |block| yield({ block => [{ "name" => "a" }, { "name" => name, "installer" => "i" }] }) }
      yield({ "agents" => [{ "name" => "a" }], "executables" => [{ "name" => name }] })
      yield({ "sources" => [SOURCES.first.merge("name" => "a"), SOURCES.last.merge("name" => name)] })
    end
  end

  # Each valid entry: with every value under every key, without each of its
  # keys, with every two fitting keys added, and with two values changed at once.
  #
  # @param valid [Array<Hash>]
  # @param keys [Array<String>]
  # @return [void]
  def entries(valid, keys)
    random = Random.new(8)
    valid.each do |entry|
      yield entry
      entry.each_key { yield entry.except(it) }
      (keys + ODD_KEYS).product(VALUES) { |key, value| yield entry.merge(key => value) }
      FITTING.slice(*keys).to_a.combination(2) { yield entry.merge(it.to_h) }
      200.times { yield entry.merge(Array.new(2) { [keys.sample(random:), VALUES.sample(random:)] }.to_h) }
    end
  end

  # @param node [Hash] a schema of the same object
  # @return [Array<String>]
  def collect(node)
    parts = node.values_at("oneOf", "anyOf", "allOf").compact.flatten + node.values_at("if", "then", "else").compact
    parts << schema.dig(*node["$ref"].delete_prefix("#/").split("/")) if node["$ref"]
    node.fetch("properties", {}).keys + parts.flat_map { collect(it) }
  end
end
