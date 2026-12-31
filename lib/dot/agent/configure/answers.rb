# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # The answers one `configure` run was given or collected: the flows, one
      # choice per block, and the agents. It is the `--answers` format, and
      # what `.dota.customizations.yml` holds:
      #
      #   flow: manual
      #   sources:
      #     bundled: keep
      #     google-cloud-data: unfilter
      #   skills:
      #     postgres-analytics: drop
      #   executables:
      #     openlanes: keep
      #   agents: [claude, codex]
      #
      # `flow` is a list when several were combined: `flow: [ruby, python]`.
      # Any part may be left out; a missing choice is asked, or taken from
      # the flow. `true` and `false` mean keep and drop.
      #
      # @!attribute [r] flows
      #   @return [Array<String>] the configurations to start from; empty when not answered
      # @!attribute [r] choices
      #   @return [Hash{String => String}] block id (`sources/bundled`) => keep, unfilter or drop
      # @!attribute [r] agents
      #   @return [Array<String>, nil] the agents chosen; nil when not answered
      Answers = Data.define(:flows, :choices, :agents) do
        # @return [Answers] nothing answered
        def self.none = new(flows: [], choices: {}, agents: nil)

        # Reads a document in the answers format.
        #
        # @param document [Hash] parsed YAML
        # @param blocks [Array<Block>] what may be answered
        # @param agents [Array<String>] the agents that may be chosen
        # @param strict [Boolean] refuse what does not fit; false drops it, as for saved answers
        #   that an older gem wrote
        # @return [Answers]
        # @raise [ConfigError] when strict and a key, a name or a value is wrong
        def self.parse(document, blocks:, agents:, strict: true)
          Reading.new(blocks:, known_agents: agents, strict:).call(document)
        end

        # @param block [Block]
        # @return [String, nil] keep, unfilter or drop; nil when not answered
        def choice(block) = choices[block.id]

        # @return [Hash] the answers format, ready for YAML
        def to_document
          by_kind = Blocks::KINDS.to_h { |kind| [kind, sections(kind)] }.reject { |_, section| section.empty? }
          { "flow" => flows.one? ? flows.first : flows, **by_kind, "agents" => agents }.compact
        end

        private

        # @param kind [String]
        # @return [Hash{String => String}]
        def sections(kind)
          choices.filter_map { |id, value| [id.delete_prefix("#{kind}/"), value] if id.start_with?("#{kind}/") }.to_h
        end
      end
    end
  end
end
