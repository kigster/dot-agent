# frozen_string_literal: true

require "fileutils"
require "json"
require "json_schemer"
require "stringio"
require "tmpdir"
require "yaml"

# `#check`, and its agreement with resources/configuration.schema.json.
#
# The schema and the checks inside the installer say the
# same thing twice, in two dialects, because neither can do the other's job.
# The schema is what an editor and this suite can read; the installer's
# checks are what actually protect a run, and they cannot tell an editor
# anything.
#
# Two statements of one rule drift. So the same bad configurations are fed to
# both here, and both have to refuse them.
RSpec.describe Dot::Agent::Sources, "#check" do
  subject(:sources) { described_class.new(paths:, reporter:) }

  let(:resources) { File.expand_path("../../../../resources", __dir__) }
  let(:schema_document) { JSON.parse(File.read(File.join(resources, "configuration.schema.json"))) }
  let(:schema) { Dot::Agent::ConfigurationSchema.new(File.join(resources, "configuration.schema.json")) }
  let(:tmp) { Dir.mktmpdir("schema-agreement") }
  let(:paths) do
    Dot::Agent::Paths.new(resources:, work: File.join(tmp, "work"), agents: File.join(tmp, ".agents"),
                          claude: File.join(tmp, ".claude"), home: tmp)
  end
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:config_file) { paths.config_file }
  let(:source) { { "name" => "up", "type" => "skills", "repo" => "git@example.com:x.git" } }
  let(:doc) { { "sources" => [source] } }

  before do
    FileUtils.mkdir_p(File.dirname(config_file))
    File.write(paths.marker, YAML.dump(Dot::Agent::Sources::ConfigurationFile::MARKER))
    File.write(config_file, YAML.dump(doc))
  end

  after { FileUtils.rm_rf(tmp) }

  # @return [Boolean] whether the schema accepts the document
  def schema_accepts? = schema.violations(doc).none?

  # @return [Boolean] whether the installer accepts the document
  def installer_accepts?
    sources.check
    true
  rescue Dot::Agent::ConfigError
    false
  end

  it { expect(sources.check).to be_a(Dot::Agent::Sources::Configuration) }

  it "says it is valid" do
    sources.check
    expect(err.string).to include("~/.config/dot-agent/profile/config/configuration.yml is valid")
  end

  describe "when there is no configuration" do
    before { FileUtils.rm_f(config_file) }

    it { expect { sources.check }.to raise_error(Dot::Agent::ConfigError, /no configuration at/) }

    it "seeds nothing, though there is an example to seed from" do
      expect { sources.check }.to raise_error(Dot::Agent::ConfigError)
      expect(File.exist?(config_file)).to be(false)
    end
  end

  describe "when a source is invalid" do
    let(:source) { super().merge("type" => "wat") }

    it("names the file and the source") { expect { sources.check }.to raise_error(Dot::Agent::ConfigError, /configuration\.yml: up: type: "wat"/) }
  end

  describe "the committed example, which is the file everyone starts from" do
    let(:doc) { YAML.safe_load_file(paths.example_config) }

    it { expect(schema.violations(doc)).to be_empty }
  end

  it("declares the 2020-12 dialect, whose unevaluatedProperties this leans on") { expect(schema_document["$schema"]).to eq("https://json-schema.org/draft/2020-12/schema") }

  # `additionalProperties: false` could not express the misspelled-key case:
  # `repo` is evaluated inside a `oneOf` branch, so it would be rejected along
  # with the typo. Catching the typo while admitting the branch's own keys is
  # what `unevaluatedProperties` is for, and it is why the schema is 2020-12.
  {
    "an absolute source" => [{ "path" => "/tmp" }, false],
    "an escaping source" => [{ "path" => "a/../b" }, false],
    "an escaping name" => [{ "name" => "../b" }, false],
    "an escaping local source" => [{ "local" => "src/../b", "repo" => nil }, false],
    "a local source" => [{ "local" => "src/skills", "repo" => nil }, true],
    "a bundled source" => [{ "bundled" => true, "repo" => nil }, true],
    "a bundled source that is false" => [{ "bundled" => false, "repo" => nil }, false],
    "a bundled source of plugins" => [{ "bundled" => true, "repo" => nil, "type" => "plugins" }, false],
    "a bundled source with a repo" => [{ "bundled" => true }, false],
    "a bundled source with a path" => [{ "bundled" => true, "repo" => nil, "path" => "skills" }, false],
    "a source both bundled and local" => [{ "bundled" => true, "local" => "src/skills", "repo" => nil }, false],
    "a local source outside src/" => [{ "local" => "config", "repo" => nil }, false],
    "an absolute local source" => [{ "local" => "/src/skills", "repo" => nil }, false],
    "a local source of plugins" => [{ "local" => "src/plugins", "repo" => nil, "type" => "plugins" }, true],
    "a local command source" => [{ "local" => "src/x", "repo" => nil, "type" => "command" }, false],
    "a local source with install:" => [{ "local" => "src/skills", "repo" => nil, "install" => "true" }, false],
    "a local source with adopt:" => [{ "local" => "src/skills", "repo" => nil, "adopt" => ["plugins"] }, false],
    "a path with a backslash" => [{ "path" => "a\\b" }, false],
    "a path with a control character" => [{ "path" => "a\tb" }, false],
    "a path with a space" => [{ "path" => "my skills" }, true],
    "a path that is only a dot" => [{ "path" => "." }, false],
    "a name with a slash" => [{ "name" => "a/b" }, false],
    "a name starting with a dot" => [{ "name" => ".hidden" }, false],
    "the manifest's own name" => [{ "name" => "manifest.json" }, false],
    "the manifest's own name, in capitals" => [{ "name" => "Manifest.JSON" }, false],
    "the name of the copy step's own file" => [{ "name" => "copying.json" }, false],
    "the name of the copy step's own file, in capitals" => [{ "name" => "Copying.JSON" }, false],
    "a name with dots and dashes" => [{ "name" => "google-cloud.data_1" }, true],
    "a name with a newline in it" => [{ "name" => "up\nok" }, false],
    "an escaping path hidden behind a newline" => [{ "path" => "../x\nok" }, false],
    "an escaping local source hidden behind a newline" => [{ "local" => "src/../x\nsrc/ok", "repo" => nil }, false],
    "a plain skills source" => [{}, true],
    "a misspelled include_skills" => [{ "include_skils" => "/x/" }, false],
    "both include_skills and exclude_skills, which apply in order" => [{ "include_skills" => "/a/", "exclude_skills" => "/b/" }, true],
    "a filter key with nothing under it" => [{ "include_skills" => nil }, false],
    "both agents and exclude_agents" => [{ "agents" => ["claude"], "exclude_agents" => ["codex"] }, false],
    "install: on a source that clones" => [{ "install" => "true" }, false],
    "a plugin filter on a skills source" => [{ "include_plugins" => "/x/" }, false],
    "adopt: on a skills source" => [{ "adopt" => ["plugins"] }, false],
    "a type nothing implements" => [{ "type" => "wat" }, false],
    "no type at all" => [{ "type" => nil }, false],
    "a command source" => [{ "type" => "command", "repo" => nil, "install" => "true" }, true],
    "a command with nothing to run" => [{ "type" => "command", "repo" => nil }, false],
    "repo: on a command source" => [{ "type" => "command", "install" => "t" }, false],
    "an adopt: nothing recognises" => [{ "type" => "command", "repo" => nil, "install" => "t", "adopt" => ["commands"] }, false],
    "a framework source" => [{ "type" => "framework", "repo" => nil, "install" => "true" }, true],
    "a framework aimed at one agent" => [{ "type" => "framework", "repo" => nil, "install" => "true", "agents" => ["claude"] }, true],
    "a framework with nothing to run" => [{ "type" => "framework", "repo" => nil }, false],
    "repo: on a framework source" => [{ "type" => "framework", "install" => "t" }, false],
    "include_skills on a framework source" => [{ "type" => "framework", "repo" => nil, "install" => "t", "include_skills" => "/x/" }, false],
    "exclude_plugins on a framework source" => [{ "type" => "framework", "repo" => nil, "install" => "t", "exclude_plugins" => "/x/" }, false],
    "adopt: on a framework source" => [{ "type" => "framework", "repo" => nil, "install" => "t", "adopt" => ["skills"] }, false],
    "path: on a framework source" => [{ "type" => "framework", "repo" => nil, "install" => "t", "path" => "x" }, false]
  }.each do |label, (over, acceptable)|
    describe "with #{label}" do
      let(:source) { super().merge(over).reject { |key, value| %w[repo type].include?(key) && value.nil? } }

      it("the schema agrees") { expect(schema_accepts?).to be(acceptable) }
      it("the installer agrees") { expect(installer_accepts?).to be(acceptable) }
    end
  end

  # uniqueItems compares whole entries, so a name repeated with another
  # repository passes it; both validators check names on their own.
  describe "one name on two different sources" do
    let(:doc) { { "sources" => [{ "name" => "up", "type" => "skills", "repo" => "r" }, { "name" => "Up", "type" => "skills", "repo" => "s" }] } }

    it { expect(schema.violations(doc)).to eq(["/sources duplicate-name"]) }
    it { expect { sources.check }.to raise_error(Dot::Agent::ConfigError, /up named more than once/) }
  end

  # Every command that loops over the agents (`hooks`, `install`, `purge`)
  # would otherwise do one agent twice, and take its own first write for
  # somebody else's.
  %w[agents executables].each do |kind|
    describe "one name twice under #{kind}:" do
      let(:doc) { { kind => [{ "name" => "claude" }, { "name" => "claude", "exists" => "true" }] } }

      it { expect(schema.violations(doc)).to eq(["/#{kind} duplicate-name"]) }
      it { expect { sources.check }.to raise_error(Dot::Agent::ConfigError, /#{kind}: claude named more than once/) }
    end
  end

  describe "keys nothing reads" do
    {
      "a misspelled top-level key" => [{ "sorces" => [] }, false],
      "update: on a tool entry, which both of them read" => [{ "executables" => [{ "name" => "bt", "installer" => "curl x | sh", "update" => "bt update" }] }, true],
      "a misspelled key on an agent" => [{ "agents" => [{ "name" => "claude", "instaler" => "curl x | sh" }] }, false],
      "two sources under one name" => [{ "sources" => Array.new(2) { { "name" => "up", "type" => "skills", "repo" => "r" } } }, false],
      "a source that is not a mapping" => [{ "sources" => ["up"] }, false],
      "two sources whose names differ only in case" => [{ "sources" => [{ "name" => "up", "type" => "skills", "repo" => "r" },
                                                                        { "name" => "Up", "type" => "skills", "repo" => "s" }] }, false]
    }.each do |label, (document, acceptable)|
      describe "with #{label}" do
        let(:doc) { document }

        it("the schema agrees") { expect(schema_accepts?).to be(acceptable) }
        it("the installer agrees") { expect(installer_accepts?).to be(acceptable) }
      end
    end
  end

  describe "the hooks: section" do
    # A command hook on PreToolUse, with these settings.
    guard = ->(over = {}) { { "PreToolUse" => [{ "matcher" => "Bash", "hooks" => [{ "type" => "command", "command" => "true" }.merge(over).compact] }] } }
    matching = ->(matcher) { { "PreToolUse" => [guard.call["PreToolUse"].first.merge("matcher" => matcher)] } }
    # A hook of another shape, on PreToolUse unless said.
    hook = ->(handler, event = "PreToolUse") { { event => [{ "hooks" => [handler] }] } }

    {
      "no event" => [{}, true],
      "nothing under it" => [nil, false],
      "a list" => [[], false],
      "a command hook" => [guard.call, true],
      "every setting of a command hook" => [guard.call("args" => ["-x", ""], "async" => true, "asyncRewake" => false, "shell" => "bash", "timeout" => 5,
                                                       "statusMessage" => "Checking", "onFailure" => "block", "commandWindows" => "x",
                                                       "additionalContextLimit" => 0, "if" => "Bash(git *)"), true],
      "a script" => [guard.call("command" => nil, "script" => "src/hooks/guard.sh"), true],
      "a script outside src/hooks/" => [guard.call("command" => nil, "script" => "src/guard.sh"), false],
      "a script that climbs out" => [guard.call("command" => nil, "script" => "src/hooks/../../x"), false],
      "an absolute script" => [guard.call("command" => nil, "script" => "/src/hooks/guard.sh"), false],
      "a script hidden behind a newline" => [guard.call("command" => nil, "script" => "x\nsrc/hooks/guard.sh"), false],
      "a script with a newline at its end" => [guard.call("command" => nil, "script" => "src/hooks/guard.sh\n"), false],
      "a script and a command" => [guard.call("script" => "src/hooks/guard.sh"), false],
      "neither a script nor a command" => [guard.call("command" => nil), false],
      "an empty command" => [guard.call("command" => ""), false],
      "a misspelled event" => [{ "PreToolUsed" => guard.call["PreToolUse"] }, false],
      "an event only Codex has" => [{ "PreModelRequest" => guard.call["PreToolUse"] }, true],
      "an event with no groups" => [{ "Stop" => [] }, false],
      "an event that is a mapping" => [{ "Stop" => {} }, false],
      "a group that is a string" => [{ "Stop" => ["true"] }, false],
      "a group with no hooks" => [{ "Stop" => [{ "matcher" => "x" }] }, false],
      "a group with an empty list" => [{ "Stop" => [{ "hooks" => [] }] }, false],
      "a matcher that is a list" => [{ "PreToolUse" => [{ "matcher" => ["Bash"], "hooks" => [{ "type" => "command", "command" => "true" }] }] }, false],
      "a matcher with nothing in it" => [{ "PreToolUse" => [{ "matcher" => nil, "hooks" => [{ "type" => "command", "command" => "true" }] }] }, false],
      "a matcher that is no regular expression" => [matching.call("Bash("), false],
      "a matcher whose parts do not fit together" => [matching.call("Bash|*"), false],
      "a matcher in Ruby's own dialect" => [matching.call("\\ABash"), false],
      "a matcher for everything" => [matching.call("*"), true],
      "an empty matcher" => [matching.call(""), true],
      "a matcher with a lookahead" => [matching.call("^(?!Read$)"), true],
      "a list of names" => [matching.call("Edit, Write|mcp__a-b__c"), true],
      "a misspelled group key" => [{ "Stop" => [{ "macher" => "x", "hooks" => [{ "type" => "command", "command" => "true" }] }] }, false],
      "a handler that is a string" => [hook.call("true"), false],
      "a handler with no type" => [hook.call({ "command" => "true" }), false],
      "a type no agent has" => [hook.call({ "type" => "shell", "command" => "true" }), false],
      "a misspelled handler key" => [guard.call("timout" => 5), false],
      "a key of another type" => [guard.call("url" => "https://example.com"), false],
      "an if: on an event that never evaluates it" => [hook.call({ "type" => "command", "command" => "true", "if" => "Bash(git *)" }, "Stop"), false],
      "a timeout of zero" => [guard.call("timeout" => 0), false],
      "a timeout of a day" => [guard.call("timeout" => 86_400), true],
      "a timeout meant as milliseconds" => [guard.call("timeout" => 600_000), false],
      "an endless timeout" => [guard.call("timeout" => 1e30), false],
      "a timeout in words" => [guard.call("timeout" => "5"), false],
      "a fractional timeout" => [guard.call("timeout" => 1.5), false],
      "a whole timeout written as a fraction" => [guard.call("timeout" => 5.0), true],
      "an onFailure nothing knows" => [guard.call("onFailure" => "stop"), false],
      "a shell nothing knows" => [guard.call("shell" => "fish"), false],
      "an async in words" => [guard.call("async" => "yes"), false],
      "args that are a string" => [guard.call("args" => "-x"), false],
      "a negative context limit" => [guard.call("additionalContextLimit" => -1), false],
      "an HTTP hook" => [hook.call({ "type" => "http", "url" => "https://example.com", "headers" => { "A" => "b" }, "allowedEnvVars" => ["A"] }), true],
      "an HTTP hook with no url" => [hook.call({ "type" => "http" }), false],
      "an HTTP hook with a numeric header" => [hook.call({ "type" => "http", "url" => "https://example.com", "headers" => { "A" => 1 } }), false],
      "an MCP tool hook" => [hook.call({ "type" => "mcp_tool", "server" => "s", "tool" => "t", "input" => { "a" => 1 } }), true],
      "an MCP tool hook with no tool" => [hook.call({ "type" => "mcp_tool", "server" => "s" }), false],
      "a prompt hook" => [hook.call({ "type" => "prompt", "prompt" => "Is it safe?", "model" => "m" }), true],
      "an agent hook with no prompt" => [hook.call({ "type" => "agent" }), false]
    }.each do |label, (section, acceptable)|
      describe "with #{label}" do
        let(:doc) { { "hooks" => section } }

        it("the schema agrees") { expect(schema_accepts?).to be(acceptable) }
        it("the installer agrees") { expect(installer_accepts?).to be(acceptable) }
      end
    end

    it "names the same events in both" do
      expect(schema_document.dig("properties", "hooks", "properties").keys).to match_array(Dot::Agent::Hooks::Vocabulary::EVENTS)
    end

    describe "an event with a typo" do
      let(:doc) { { "hooks" => { "PreToolUze" => [] } } }

      it("suggests the event that was meant") { expect { sources.check }.to raise_error(Dot::Agent::ConfigError, /did you mean PreToolUse\?/) }
    end
  end
end
