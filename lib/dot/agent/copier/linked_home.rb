# frozen_string_literal: true

module Dot
  module Agent
    class Copier
      # ~/.agents is a symlink, for example to a checkout of a dotfiles
      # repository. Replacing it with a directory is what breaks a machine set
      # up that way, so it is never done without --overwrite.
      class LinkedHome < Error
        # @return [Integer] EX_DATAERR
        def exit_code = 65
      end
    end
  end
end
