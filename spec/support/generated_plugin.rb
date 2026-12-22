# frozen_string_literal: true

require "json"
require "open3"
require_relative "hooks_profile"

# A generated plugin, loaded by Node and handed events by drive_plugin.mjs.
# Set `agent`, `event`, `matcher` and `body` for the one hook it runs, and
# `steps` for the events. Skipped where there is no Node that runs TypeScript.
RSpec.shared_context "with a generated plugin" do
  include_context "with a hooks profile"

  let(:agents) { [agent] }
  let(:files) do
    { "pi" => pi_file, "amp" => File.join(home, ".config", "amp", "plugins", "dota-hooks.ts"),
      "opencode" => File.join(home, ".config", "opencode", "plugins", "dota-hooks.ts") }
  end
  let(:handler) { { "type" => "command", "script" => "src/hooks/hook.sh" } }
  let(:event) { "PreToolUse" }
  let(:matcher) { nil }
  let(:section) { { event => [{ "matcher" => matcher, "hooks" => [handler] }.compact] } }
  # The hook adds its input to `log` as one line, then does what `body` says.
  let(:body) { "exit 0" }
  let(:scripts) { { "hook.sh" => "#!/bin/sh\ninput=$(cat)\nprintf '%s\\n' \"$input\" >> #{log}\n#{body}\n" } }
  let(:log) { File.join(home, "seen") }
  let(:run) { drive(*steps) }
  # What the hook was given, one entry per run; nothing when it never ran.
  let(:seen) { run && (File.exist?(log) ? File.readlines(log).map { JSON.parse(it) } : []) }
  let(:answers) { run["answers"].map { it["answer"] } }
  let(:answer) { answers.last }

  before do
    skip "no Node that runs TypeScript" unless PluginDriver.node?
    install(typescript: true)
  end

  # @yield what to time
  # @return [Float]
  def seconds
    from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - from
  end

  # @param steps [Array<Array(String, Hash)>] events and their payloads
  # @return [Hash] what the plugin answered, and what else it did
  def drive(*steps)
    script = File.expand_path("drive_plugin.mjs", __dir__)
    out, err, status = Open3.capture3("node", script, agent, files.fetch(agent), home, stdin_data: JSON.generate(steps))
    raise "the plugin failed: #{err}" unless status.success?

    JSON.parse(out)
  end
end

# What this machine has to run a plugin with.
module PluginDriver
  # @return [Boolean] whether node is on PATH and runs TypeScript files
  def self.node?
    @node ||= [Open3.capture2e("node", "-e", "process.exit(process.features.typescript ? 0 : 1)").last.success?]
    @node.first
  rescue Errno::ENOENT
    false
  end
end
