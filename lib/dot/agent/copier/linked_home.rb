# frozen_string_literal: true

module Dot
  module Agent
    class Copier
      # ~/.agents is a symlink. Replacing it with a directory could strand
      # whatever the link points at, so it is never done without --overwrite.
      class LinkedHome < Error
        # @return [Integer] EX_DATAERR
        def exit_code = 65
      end
    end
  end
end
