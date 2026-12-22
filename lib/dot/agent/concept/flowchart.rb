# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # One flowchart as it is written.
      #
      # @!attribute [r] title
      #   @return [String]
      # @!attribute [r] source
      #   @return [String] Mermaid
      Flowchart = Data.define(:title, :source)
    end
  end
end
