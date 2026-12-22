# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      class Marketplace
        # Antigravity keeps the plugins people add in one folder with those it
        # installed, so its own command has to tell them apart.
        class Antigravity < Marketplace
          # @return [Answer]
          def list = unread("its plugins are not looked at, those you added included; `agy plugin` lists and removes them")
        end
      end
    end
  end
end
