# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # One editor `--with` knows: what it is called, which programs may run
      # it, the flags that make it wait for the file to be closed, and, for a
      # desktop editor, how to get its shell command onto PATH.
      #
      # @!attribute [r] name
      #   @return [String] the `--with` value
      # @!attribute [r] binaries
      #   @return [Array<String>] program names, tried in this order
      # @!attribute [r] flags
      #   @return [Array<String>] arguments that go before the file
      # @!attribute [r] install_hint
      #   @return [String, nil] how to install the shell command; nil for a terminal editor
      Editor = Data.define(:name, :binaries, :flags, :install_hint) do
        # @param binary [String] the program found on PATH
        # @param file [String] the file to open
        # @return [Array<String>] the argument vector, with no shell involved
        def command(binary, file) = [binary, *flags, file]

        # @return [String] why nothing could be run, and what to do about it
        def missing_message
          named = binaries.map { "`#{it}`" }.join(", ")
          lead = binaries.one? ? "`#{binaries.first}` is not on PATH" : "none of #{named} is on PATH"
          [lead, install_hint].compact.join(". ")
        end
      end
    end
  end
end
