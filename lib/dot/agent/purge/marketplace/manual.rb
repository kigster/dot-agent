# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      class Marketplace
        # An agent whose packages dota leaves to a person. Amp has no command for
        # them. opencode has `opencode plugin remove`, but its list is text for
        # people and starts a background server.
        class Manual < Marketplace
          # @return [Answer]
          def list = unread("packages it installed itself are not looked at; #{program} removes them")
        end
      end
    end
  end
end
