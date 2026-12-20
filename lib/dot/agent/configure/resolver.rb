# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Configure
      # Turns `--with`, $VISUAL and $EDITOR into the argument vector that opens
      # a file.
      class Resolver
        # @param env [Hash{String => String}] usually ENV
        def initialize(env)
          @env = env
        end

        # @param file [String] the file to open
        # @param with [String, nil] a `--with` value
        # @return [Array<String>] the program and its arguments, the file last
        # @raise [UsageError] when no editor is chosen, known, or installed
        def call(file, with: nil)
          with ? named(Editors.fetch(with), file) : from_environment(file)
        end

        private

        # @return [Hash{String => String}]
        attr_reader :env

        # @param editor [Editor]
        # @param file [String]
        # @return [Array<String>]
        def named(editor, file)
          locator = Locator.new(env["PATH"])
          editor.binaries.each do |binary|
            found = locator.find(binary)
            return editor.command(binary, file) if found
          end
          raise UsageError, editor.missing_message
        end

        # $VISUAL first, then $EDITOR. A value such as `code --wait` is split
        # into words and run without a shell.
        #
        # @param file [String]
        # @return [Array<String>]
        def from_environment(file)
          words = %w[VISUAL EDITOR].filter_map { present(env[it]) }.first
          raise UsageError, "set $VISUAL or $EDITOR, or pass --with (#{Editors.names.join(", ")})" unless words

          [*Shellwords.split(words), file]
        rescue ArgumentError => e
          raise UsageError, "cannot read the editor command: #{e.message}"
        end

        # @param value [String, nil]
        # @return [String, nil] value, unless it is nil or blank
        def present(value) = (value if value && !value.strip.empty?)
      end
    end
  end
end
