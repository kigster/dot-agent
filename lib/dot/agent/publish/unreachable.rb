# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # git could not read a repository: it is not there, or this user may not see it.
      class Unreachable < ConfigError
      end
    end
  end
end
