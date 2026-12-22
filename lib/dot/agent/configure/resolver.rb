# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Configure
      # Turns `--with`, $VISUAL and $EDITOR into the command that opens a
      # file, and checks that its program exists.
      class Resolver
        # @param env [Hash{String => String}] usually ENV
        def initialize(env)
          @env = env
          @locator = Locator.new(env["PATH"])
        end

        # @param file [String] the file to open
        # @param with [String, nil] a `--with` value
        # @return [Invocation]
        # @raise [UsageError] when no editor is chosen, known, or installed
        def call(file, with: nil)
          with ? named(Editors.fetch(with), file) : from_environment(file)
        end

        private

        # @return [Hash{String => String}]
        attr_reader :env

        # @return [Locator]
        attr_reader :locator

        # @param editor [Editor]
        # @param file [String]
        # @return [Invocation]
        def named(editor, file)
          editor.binaries.each do |binary|
            found = locator.find(binary)
            return Invocation.new(argv: editor.command(found, file), typed: editor.command(binary, file)) if found
          end
          raise UsageError, editor.missing_message
        end

        # $VISUAL first, then $EDITOR. A value such as `code --wait` is split
        # into words and run without a shell, with its flag to wait added when
        # it needs one ({Editors.waiting}).
        #
        # @param file [String]
        # @return [Invocation]
        def from_environment(file)
          variable, value = chosen
          words = Shellwords.split(value)
          found = locator.find(words.first) ||
                  raise(UsageError, "$#{variable} names #{words.first.inspect}, which is not an executable on PATH")

          arguments = [*Editors.waiting(words), *words.drop(1), file]
          Invocation.new(argv: [found, *arguments], typed: [words.first, *arguments])
        rescue ArgumentError => e
          raise UsageError, "cannot read $#{variable}: #{e.message}"
        end

        # @return [Array<String>] the first of $VISUAL and $EDITOR that is not blank, with its name
        # @raise [UsageError] when both are blank
        def chosen
          %w[VISUAL EDITOR].each do |name|
            value = env[name]
            return [name, value] if value && !value.strip.empty?
          end
          raise UsageError, "set $VISUAL or $EDITOR, or pass --with (#{Editors.names.join(", ")})"
        end
      end
    end
  end
end
