# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # How a path reads in the output: relative to the work directory when it
      # is inside it, `~/…` when it is under $HOME, absolute otherwise.
      #
      # @!attribute [r] work
      #   @return [String] the work directory, as this run spells it
      # @!attribute [r] home
      #   @return [String] the user's home directory
      Labels = Data.define(:work, :home) do
        # @param path [String]
        # @return [String] `.sources/up`, `skills/alpha`, or the path as given
        def short(path) = path.delete_prefix("#{work}/")

        # A file name may hold a line break or an escape sequence, which would
        # break up a report or reach the terminal as a command.
        #
        # @param text [String]
        # @return [String] as it is, or quoted and escaped when it cannot be printed
        def self.printable(text) = text.valid_encoding? && !text.match?(/[[:cntrl:]]/) ? text : text.inspect

        # @param path [String]
        # @return [String] the path with $HOME spelled `~`, fit to print
        def tilde(path) = Labels.printable(path.b.sub(%r{\A#{Regexp.escape(home.b)}(?=/|\z)}n, "~").force_encoding(path.encoding))
      end
    end
  end
end
