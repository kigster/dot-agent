# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # One part of the shipped configuration that installs something, and
      # so gets one question: a source, a skill of the bundled source, or an
      # executable.
      #
      # @!attribute [r] kind
      #   @return [String] sources, skills or executables, the key it is saved under
      # @!attribute [r] name
      #   @return [String]
      # @!attribute [r] filtered
      #   @return [Boolean] whether it carries include_* or exclude_* filters that can be removed
      Block = Data.define(:kind, :name, :filtered) do
        # @return [String] the step it is asked as, and its key in the answers
        def id = "#{kind}/#{name}"

        # @return [Array<String>] the answers it takes: keep, unfilter (only when filtered), drop
        def choices = filtered ? %w[keep unfilter drop] : %w[keep drop]

        # @return [String] what it is, in one word
        def noun = kind.delete_suffix("s")
      end
    end
  end
end
