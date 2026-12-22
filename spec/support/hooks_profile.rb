# frozen_string_literal: true

require "fileutils"
require "json"
require "stringio"
require "tmpdir"
require "yaml"

# A scratch home whose profile declares hooks, and the facade over it. Set
# `agents` and `section` for the configuration, and `scripts` for the programs
# under src/hooks/.
RSpec.shared_context "with a hooks profile" do
  let(:home) { File.realpath(Dir.mktmpdir("hooks-")) }
  let(:paths) { Dot::Agent::Paths.default(env: {}, home:) }
  let(:err) { StringIO.new }
  let(:reporter) { Dot::Agent::Reporter.new(err:, color: false) }
  let(:hooks) { Dot::Agent::Hooks.new(paths:, reporter:) }
  let(:agents) { %w[claude] }
  let(:guard) { { "type" => "command", "command" => "guard" } }
  let(:section) { { "PreToolUse" => [{ "matcher" => "Bash", "hooks" => [guard] }] } }
  let(:scripts) { {} }

  let(:settings) { File.join(home, ".claude", "settings.json") }
  let(:codex_file) { File.join(home, ".codex", "hooks.json") }
  let(:grok_file) { File.join(home, ".grok", "hooks", "dota.json") }
  let(:pi_file) { File.join(home, ".pi", "agent", "extensions", "dota-hooks.ts") }
  let(:record) { paths.hooks_record }

  before { scripts.each { |name, body| write(File.join(paths.profile, "src", "hooks", name), body, 0o755) } }

  after { FileUtils.rm_rf(home) }

  # @param section [Hash] the `hooks:` section
  # @param agents [Array<String>]
  # @return [Dot::Agent::Sources::Configuration]
  def configured(section: self.section, agents: self.agents)
    Dot::Agent::Sources::Configuration.new("agents" => agents.map { { "name" => it } }, "hooks" => section)
  end

  # @param names [Array<String>]
  # @param configuration [Dot::Agent::Sources::Configuration]
  # @return [void]
  def install(*names, configuration: configured, **)
    FileUtils.mkdir_p(paths.profile)
    hooks.install(configuration, names, **)
  end

  # @param path [String]
  # @param body [String]
  # @param mode [Integer]
  # @return [void]
  def write(path, body, mode = 0o644)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, body)
    File.chmod(mode, path)
  end

  # @param path [String]
  # @return [Object]
  def json(path) = JSON.parse(File.read(path))
end
