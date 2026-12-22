# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      class Marketplace
        # `grok plugin`, see the user guide Grok installs in ~/.grok/docs
        class Grok < Marketplace
          # @return [Array<String>] see {Marketplace::WRITES}
          WRITES = %w[installed-plugins config.toml].freeze

          private

          # @return [Hash{String => String}]
          def environment = { "GROK_HOME" => home.root }

          # Grok reads Claude Code's plugins as well, so only those in its own folder count.
          #
          # @return [Answer]
          def read
            folder = File.join(home.root, "installed-plugins")
            found = list!(json("plugin", "list", "--json")).select { safe?(it.fetch("name")) && inside?(it.fetch("path"), folder) }
            Answer.new(plugins: found.map { plugin(it["name"], it["source"]) }, notes: [], known: true)
          end

          # @param path [String]
          # @param folder [String]
          # @return [Boolean]
          def inside?(path, folder)
            [folder, (File.realpath(folder) if File.exist?(folder))].compact.any? { path.start_with?("#{it}/") }
          end

          # @param name [String]
          # @param source [String, nil]
          # @return [Plugin]
          def plugin(name, source)
            Plugin.new(id: name, remove: ["plugin", "uninstall", name, "--confirm", "--keep-data"],
                       reinstall: ["grok", "plugin", "install", source || name])
          end
        end
      end
    end
  end
end
