# frozen_string_literal: true

module Dot
  module Agent
    # Starts the CLI. The executables and the Aruba suite both build one, each
    # with its own argv and streams, and it exits only through kernel.exit.
    #
    # Everything dota prints passes a {MaskedStream}, dry-cli's own errors,
    # which quote the whole command line, included.
    class Launcher
      # @param argv [Array<String>]
      # @param stdin [IO]
      # @param stdout [IO]
      # @param stderr [IO]
      # @param kernel [#exit]
      def initialize(argv, stdin = $stdin, stdout = $stdout, stderr = $stderr, kernel = Kernel)
        @argv = argv
        @stdin = stdin
        @addresses = Checkout.secrets_in(argv)
        @stdout = masked(stdout)
        @stderr = masked(stderr)
        @kernel = kernel
      end

      # Runs the command and exits with its status.
      #
      # @return [void]
      def execute!
        # Under LC_ALL=C Ruby takes file names for ASCII, and the first `é` in one stops a command half way.
        Encoding.default_external = Encoding::UTF_8 if Encoding.default_external == Encoding::US_ASCII
        Libgit.install = !argv.intersect?(%w[-n --dry-run])
        kernel.exit(run)
      end

      private

      # @return [Array<String>]
      attr_reader :argv

      # @return [Array<String>] what the command line holds that no output may show
      attr_reader :addresses

      # @return [IO]
      attr_reader :stdin

      # @return [MaskedStream]
      attr_reader :stdout

      # @return [MaskedStream]
      attr_reader :stderr

      # @return [#exit]
      attr_reader :kernel

      # dry-cli exits by itself after help or a usage error; its status is kept.
      #
      # @return [Integer] the exit status
      def run
        with_streams { Dry::CLI.new(CLI).call(arguments: argv, out: stdout, err: stderr) }
        0
      rescue SystemExit => e
        e.status
      rescue Error => e
        stderr.puts("dota: #{e.message}")
        e.exit_code
      rescue Interrupt
        130
      rescue StandardError => e
        stderr.puts("dota: #{e.message}")
        stderr.puts(e.backtrace) if argv.intersect?(%w[-v --verbose])
        1
      end

      # @param stream [IO]
      # @return [MaskedStream]
      def masked(stream) = MaskedStream.new(stream, addresses:)

      # dry-cli hands a command its out and err streams but no input, so a
      # command that asks a question reads $stdin. Pointing $stdin at this
      # run's input is what keeps an in-process spec from waiting on the
      # terminal it was started from. $stdout and $stderr stay where they
      # were, masked, for a library that prints there.
      #
      # @yield the command
      # @return [Object] what the block returns
      def with_streams
        original = [$stdin, $stdout, $stderr]
        $stdin = stdin
        $stdout = masked($stdout)
        $stderr = masked($stderr)
        yield
      ensure
        $stdin, $stdout, $stderr = original
      end
    end
  end
end
