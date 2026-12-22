# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      class Marketplace
        # `claude plugin`: https://code.claude.com/docs/en/plugins/cli-reference
        class Claude < Marketplace
          # @return [Array<String>] see {Marketplace::WRITES}
          WRITES = %w[plugins settings.json].freeze

          # @return [Array<String>] where plugins come from that are no marketplace: Claude Code's own, those
          #   synced from claude.ai, and folders
          OWN = %w[builtin synced inline skills-dir].freeze

          private

          # @return [Hash{String => String, nil}]
          def environment = { "CLAUDE_CONFIG_DIR" => (home.root unless home.root == File.join(File.expand_path(user_home), ".claude")) }

          # @return [Answer]
          def read
            found = list!(json("plugin", "list", "--json")).select { safe?(it.fetch("id")) && !OWN.include?(it["id"].split("@").last) }
            user, elsewhere = found.partition { it["scope"] == "user" }
            notes = elsewhere.map { "#{it["id"]} stays: it is installed for the scope #{it["scope"]}, not for you" }
            Answer.new(plugins: user.map { plugin(it["id"]) }, notes:, known: true)
          end

          # @param id [String]
          # @return [Plugin]
          def plugin(id)
            Plugin.new(id:, remove: ["plugin", "uninstall", id, "--scope", "user", "--keep-data"],
                       reinstall: ["claude", "plugin", "install", id, "--scope", "user"])
          end
        end
      end
    end
  end
end
