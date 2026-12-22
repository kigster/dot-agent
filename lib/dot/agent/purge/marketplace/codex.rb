# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      class Marketplace
        # `codex plugin`, see codex-rs/cli/src/plugin_cmd.rs in https://github.com/openai/codex
        class Codex < Marketplace
          # @return [Array<String>] see {Marketplace::WRITES}
          WRITES = %w[plugins config.toml].freeze

          private

          # @return [Hash{String => String}]
          def environment = { "CODEX_HOME" => home.root }

          # What Codex installs by itself is Codex's, and is left out.
          #
          # @return [Answer]
          def read
            found = list!(json("plugin", "list", "--json").fetch("installed")).select { it.fetch("installed") && safe?(it.fetch("pluginId")) }
            ids = found.reject { it["installPolicy"] == "INSTALLED_BY_DEFAULT" }.map { it["pluginId"] }
            plugins = ids.map { Plugin.new(id: it, remove: ["plugin", "remove", it], reinstall: ["codex", "plugin", "add", it]) }
            Answer.new(plugins:, notes: [], known: true)
          end
        end
      end
    end
  end
end
