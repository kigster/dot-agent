# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # What a run was asked for and could not do. Something left out on
      # purpose (a flag, a filter, an entry with no `installer:`) is not here.
      class Shortfall
        # Starts with nothing missing.
        def initialize
          @installers = []
          @sources = []
        end

        # @return [Array<String>] the agents and executables whose installer failed
        attr_reader :installers

        # @return [Array<String>] the sources that could not be fetched, or held nothing to install
        attr_reader :sources

        # @return [Boolean]
        def empty? = installers.empty? && sources.empty?

        # @return [String] every name, by kind
        def to_s
          { "installers" => installers, "sources" => sources }.reject { |_, names| names.empty? }
                                                              .map { |kind, names| "#{kind}: #{names.join(", ")}" }.join("; ")
        end
      end
    end
  end
end
