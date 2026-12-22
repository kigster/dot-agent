# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # The `local` commands: the private profile on this machine, from its
      # creation to its removal.
      class Local < Group
        desc "Create, clone and sync your private profile, the git repository everything is installed from, or remove it all again"

        example ["g   # generate", "c   # commit", "p   # push", "l   # clone", "r   # remove"]
      end
    end
  end
end
