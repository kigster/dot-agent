# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # The answers one `configure` run was given or collected: the flow, one
      # choice per block, and the agents. It is the `--answers` format, and
      # what `.dota.customizations.yml` holds:
      #
      #   flow: custom
      #   sources:
      #     bundled: keep
      #     google-cloud-data: unfilter
      #   skills:
      #     postgres-analytics: drop
      #   executables:
      #     openlanes: keep
      #   agents: [claude, codex]
      #
      # Any part may be left out; a missing choice is asked, or taken from
      # the flow. `true` and `false` mean keep and drop.
      #
      # @!attribute [r] flow
      #   @return [String, nil]
      # @!attribute [r] choices
      #   @return [Hash{String => String}] block id (`sources/bundled`) => keep, unfilter or drop
      # @!attribute [r] agents
      #   @return [Array<String>, nil] the agents chosen; nil when not answered
      Answers = Data.define(:flow, :choices, :agents) do
        # @return [Answers] nothing answered
        def self.none = new(flow: nil, choices: {}, agents: nil)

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
          { "flow" => flow, **by_kind, "agents" => agents }.compact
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
