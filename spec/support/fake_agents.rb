# frozen_string_literal: true

require "fileutils"
require "json"

# Stand-ins for the agents' command lines, in a folder that is the whole PATH
# of the example, so that no real `claude` or `codex` can be reached. Each
# keeps its installed plugins in a file of the example's, prints them the way
# the real one does, and logs how it was called.
module FakeAgents
  # @return [Hash{String => Array<String>}] what follows the program's name when it removes something
  REMOVE = { "claude" => %w[plugin uninstall], "codex" => %w[plugin remove], "grok" => %w[plugin uninstall], "pi" => %w[remove] }.freeze

  module_function

  # @param bin [String] the folder for the program
  # @param name [String]
  # @param listing [String] what listing prints
  # @param after [String] what it prints once something was removed
  # @param remove [String] the shell line that removes; it runs with the arguments in $@
  # @return [void]
  def install(bin, name, listing:, after: listing, remove: "exit 0")
    FileUtils.mkdir_p(bin)
    File.write(File.join(bin, "#{name}.list"), listing)
    File.write(File.join(bin, "#{name}.after"), after)
    script = <<~SH
      #!/bin/sh
      echo "$0 $* HOME=$HOME CLAUDE_CONFIG_DIR=$CLAUDE_CONFIG_DIR CODEX_HOME=$CODEX_HOME GROK_HOME=$GROK_HOME PI=$PI_CODING_AGENT_DIR" >> "#{bin}/calls"
      case "$*" in
        "plugin list --json") /bin/cat "#{bin}/#{name}.list" ;;
        "#{REMOVE.fetch(name).join(" ")}"*) /bin/cp "#{bin}/#{name}.after" "#{bin}/#{name}.list"; #{remove} ;;
        *) echo "unexpected: $*" >&2; exit 64 ;;
      esac
    SH
    File.write(File.join(bin, name), script)
    File.chmod(0o755, File.join(bin, name))
  end

  # @param bin [String]
  # @return [Array<String>] every call, `name arguments HOME=...`
  def calls(bin)
    log = File.join(bin, "calls")
    File.exist?(log) ? File.readlines(log, chomp: true).map { it.delete_prefix("#{bin}/") } : []
  end
end
