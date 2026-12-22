# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      class Marketplace
        # `pi remove`. `pi list` prints text for people, so the packages are read
        # where Pi's documentation says they are declared, `packages` in its settings.json.
        class Pi < Marketplace
          # @return [Array<String>] see {Marketplace::WRITES}
          WRITES = %w[settings.json npm git].freeze

          private

          # @return [Hash{String => String}]
          def environment = { "PI_CODING_AGENT_DIR" => home.root }

          # @return [Answer]
          def read
            file = File.join(home.root, "settings.json")
            packages = File.file?(file) ? JSON.parse(File.read(file)).fetch("packages", []) : []
            sources = list!(packages).map { it.is_a?(Hash) ? it.fetch("source") : it }.select { safe?(it) }
            Answer.new(plugins: sources.map { plugin(it) }, notes: [], known: true)
          end

          # A relative path is relative to settings.json there, and to the working directory on the command line.
          #
          # @param source [String]
          # @return [Plugin]
          def plugin(source)
            address = source.start_with?(".") ? File.expand_path(source, home.root) : source
            Plugin.new(id: source, remove: ["remove", address], reinstall: ["pi", "install", address])
          end
        end
      end
    end
  end
end
