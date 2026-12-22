# frozen_string_literal: true

module Dot
  module Agent
    class AgentHomes
      # A folder in a {Place} that this user may not look into.
      #
      # @!attribute [r] path
      #   @return [String] absolute
      Closed = Data.define(:path)
    end
  end
end
