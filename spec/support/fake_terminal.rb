# frozen_string_literal: true

require "stringio"

# A captured stream that claims to be a terminal, for the paths that colour
# their output or measure the screen only for a person.
class FakeTerminal < StringIO
  def tty? = true
end
