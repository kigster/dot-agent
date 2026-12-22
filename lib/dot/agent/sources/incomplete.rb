# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # Part of an install or a refresh failed. Raised once everything that
      # could be done has been, so one broken source or vendor script does not
      # stop the rest, and a shell caller still sees the failure.
      class Incomplete < Error
      end
    end
  end
end
