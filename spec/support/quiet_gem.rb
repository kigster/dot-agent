# frozen_string_literal: true

require "rubygems/package"
require "rubygems/user_interaction"

# Builds a stand-in gem for a spec. RubyGems would announce each one on the
# terminal, in the middle of the progress dots.
module QuietGem
  # @param specification [Gem::Specification]
  # @param directory [String] what the specification's files are relative to
  # @param file [String] the .gem to write
  # @return [String] file
  def self.build(specification, directory:, file:)
    Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) { Dir.chdir(directory) { Gem::Package.build(specification, true, false, file) } }
    file
  end
end
