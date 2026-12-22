# frozen_string_literal: true

module Dot
  module Agent
    class AgentHomes
      # One coding agent's folders.
      #
      # @!attribute [r] name
      #   @return [String] as the configuration's `agents:` spells it; `shared` for ~/.agents
      # @!attribute [r] label
      #   @return [String] what its folder is called in a backup, such as `.claude`
      # @!attribute [r] root
      #   @return [String] the folder everything of the agent is in
      # @!attribute [r] places
      #   @return [Array<Place>] where people put skills and plugins
      # @!attribute [r] own
      #   @return [Array<String>] the folders in it that only the agent writes
      # @!attribute [r] marketplace
      #   @return [Boolean] whether its command line can list and remove the plugins it installed
      Home = Data.define(:name, :label, :root, :places, :own, :marketplace)
    end
  end
end
