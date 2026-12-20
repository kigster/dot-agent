# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # Shows every configured source: its type, where it comes from, how it
      # is narrowed, and what it installed. Reads only; runs nothing.
      class List < Command
        desc "Show every source in the configuration and what it installed"

        # @return [void]
        def call(profile: nil, **)
          paths = paths(profile:)
          out.puts(Sources.new(paths:, reporter:).list)
        end
      end
    end
  end
end
