# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # What every command inherits: the ui helpers, the shared flags, and the
      # objects a command hands to the library (paths, reporter, prompt).
      class Command < Dry::CLI::Command
        include Dry::CLI::UI

        # Goes before each command's own `call`. It has the flags as they were
        # understood, however they were typed: `-nv` is a dry run too.
        module BeforeCall
          # @param options [Hash]
          # @return [void]
          def call(**options)
            Libgit.install = !options[:dry_run]
            super
          end
        end

        # @param subclass [Class]
        # @return [void]
        def self.inherited(subclass)
          super
          subclass.prepend(BeforeCall)
          # A grandchild inherits its parent's options, -v included.
          return if subclass.options.any? { it.name == :verbose }

          subclass.option :profile, type: :string, desc: "Use this personal profile directory"
          subclass.option :verbose, type: :boolean, default: false, aliases: ["-v"],
                                    desc: "Print the full backtrace on failure"
        end

        private

        # @param env [Hash{String => String}]
        # @param profile [String, nil] `--profile`, or the DIRECTORY of `local generate`, as typed
        # @return [Paths] where this run reads and writes
        # @raise [UsageError] when profile reads as an address; it is not repeated, since it may hold a password
        def paths(env: ENV, profile: nil)
          base = Paths.default(env:)
          return base unless profile

          if Checkout.address?(profile)
            raise UsageError, "--profile (or DIRECTORY) names a directory on this machine, and this reads as an address, " \
                              "so it is not repeated here. Pass a path; one with a `:` and an `@` in it starts with /, ./, ../ or ~/"
          end

          base.with(profile: File.expand_path(profile))
        end

        # @return [TerminalPrompt, nil] a prompt when a person is at the terminal
        def prompt = ($stdin.tty? ? TerminalPrompt.new(input: $stdin, output: err) : nil)

        # @return [Reporter] progress lines on this command's error stream
        def reporter = Reporter.new(err:)
      end
    end
  end
end
