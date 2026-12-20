# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # `dota executables [list|install|update] [NAME...]`, over the
      # configuration's `executables:` block.
      class Executables < Tools
        desc "List, install or update the executables the configuration lists"

        example ["", "install", "install bt", "install bt --reinstall", "update", "update -n"]

        private

        # @return [String]
        def kind = "executables"
      end
    end
  end
end
