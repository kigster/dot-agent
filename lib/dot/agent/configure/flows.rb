# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Which configurations a run starts from. Those for a language or an agent
      # ({Starting}) go together, and are merged; minimal, curated and manual are
      # each about the whole configuration, so each stands alone.
      module Flows
        # @return [Array<String>] the ones that stand alone
        ALONE = %w[minimal curated manual].freeze

        # @return [Array<String>] every one, in the order the first question offers them
        NAMES = [*Starting::NAMES, *ALONE].freeze

        module_function

        # @param value [String] what `--flow` was given: one name, or several with commas between them
        # @return [Array<String>] in the order of {NAMES}, each once
        # @raise [UsageError] for a name that is none of them, or some that do not go together
        def parse(value)
          names = value.split(",").map(&:strip)
          fault = fault(names)
          fault ? raise(UsageError, "--flow #{value}: #{fault}") : NAMES & names
        end

        # @param names [Array<String>]
        # @return [String, nil] why they cannot be used together; nil when they can
        def fault(names)
          unknown = names - NAMES
          return "expected one or more of #{NAMES.join(", ")}" if names.empty?
          return "#{unknown.map(&:inspect).join(", ")}: expected some of #{NAMES.join(", ")}" unless unknown.empty?

          alone = names & ALONE
          "#{alone.first} is a whole configuration, so it goes with no other; pick it alone, or leave it out" if alone.any? && names.uniq.size > 1
        end
      end
    end
  end
end
