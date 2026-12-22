# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # The `local` commands: the private profile on this machine, from its
      # creation to its last push.
      class Local < Group
        desc "Create, clone and sync your private profile, the git repository everything is installed from"

        example ["g   # generate", "c   # commit", "p   # push", "l   # clone"]
      end
    end
  end
end
