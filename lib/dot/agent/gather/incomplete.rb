# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # Gathering finished, and something that was asked for was not taken.
      # Everything else was, so the message says what is missing.
      class Incomplete < Error
        # @param names [Array<String>]
        def initialize(names)
          super("not gathered: #{names.uniq.map { Sources::Labels.printable(it) }.join(", ")}; the reasons are above")
        end
      end
    end
  end
end
