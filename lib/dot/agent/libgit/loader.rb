# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Libgit
      # Gets rugged, which the gem does not depend on: it has to be compiled,
      # and a machine that cannot do that must still be able to install dota.
      # Loads it when it is installed, installs it when it is not, and says no
      # when that fails, after which {Libgit} asks git instead.
      #
      # Without cmake or a network it fails in under half a second, so every
      # command tries again, and says nothing about it: cmake may be there the
      # next time. Only a build that failed after a long while is remembered,
      # for this Ruby and this version of dota, and not tried again.
      class Loader
        # @return [String] the versions {Libgit} is written for
        VERSIONS = "~> 1.9"

        # @return [Numeric] seconds after which the person is told what takes so long
        QUIET = 1

        # @return [Numeric] seconds after which a failure is too slow to repeat
        SLOW = 5

        # @param memo [String] the file that remembers a failure
        # @param install [Boolean] whether it may be installed
        # @param reporter [Reporter]
        # @param library [#load, #install] where rugged comes from
        # @param quiet [Numeric] as {QUIET}
        # @param slow [Numeric] as {SLOW}
        def initialize(memo:, install:, reporter: Reporter.new, library: Library.new(VERSIONS), quiet: QUIET, slow: SLOW)
          @memo = memo
          @install = install
          @reporter = reporter
          @library = library
          @quiet = quiet
          @slow = slow
        end

        # @return [Boolean] whether rugged is loaded
        def call = library.load || (install && !failed_before? && alone { installed? }) || false

        private

        # @return [String]
        attr_reader :memo

        # @return [Boolean]
        attr_reader :install

        # @return [Reporter]
        attr_reader :reporter

        # @return [#load, #install]
        attr_reader :library

        # @return [Numeric]
        attr_reader :quiet

        # @return [Numeric]
        attr_reader :slow

        # Two builds at once break each other. Whoever comes second uses git.
        #
        # @yield installs
        # @return [Object, false] what the block returns; false when another dota is at it
        def alone
          FileUtils.mkdir_p(File.dirname(memo))
          File.open("#{memo}.lock", File::RDWR | File::CREAT) { |lock| lock.flock(File::LOCK_EX | File::LOCK_NB) && yield }
        rescue SystemCallError
          false
        end

        # @return [Boolean]
        def installed?
          start = now
          announced { library.install }
          library.load || give_up("it is installed and does not load")
        rescue StandardError, LoadError => e
          give_up(e.class) if now - start > slow
          false
        end

        # @yield installs
        # @return [Object] what the block returns
        def announced
          notice = Thread.new do
            sleep quiet
            reporter.note("installing the rugged gem, which makes dota faster; this happens once and takes about a minute")
          end
          yield
        ensure
          notice.kill
        end

        # @param reason [#to_s]
        # @return [nil]
        def give_up(reason)
          File.write(memo, circumstances)
          reporter.note("rugged could not be installed (#{reason}), so dota uses git, which is slower. To try again: gem install rugged")
        end

        # @return [Float]
        def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        # @return [String] what a failure is remembered for
        def circumstances = "#{RUBY_ENGINE} #{RUBY_VERSION} #{RUBY_PLATFORM}, dota #{VERSION}\n"

        # @return [Boolean]
        def failed_before? = File.file?(memo) && File.read(memo) == circumstances
      end
    end
  end
end
