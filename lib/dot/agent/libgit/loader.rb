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
        # @param load [#call] loads rugged, or raises LoadError
        # @param installer [#call] installs it, and returns the load paths of what it installed
        # @param quiet [Numeric] as {QUIET}
        # @param slow [Numeric] as {SLOW}
        def initialize(memo:, install:, reporter: Reporter.new, load: method(:load_gem), installer: method(:install_gem), quiet: QUIET, slow: SLOW)
          @memo = memo
          @install = install
          @reporter = reporter
          @load = load
          @installer = installer
          @quiet = quiet
          @slow = slow
        end

        # @return [Boolean] whether rugged is loaded
        def call
          loaded? || (install && !failed_before? && installed? && loaded?)
        end

        private

        # @return [String]
        attr_reader :memo

        # @return [Boolean]
        attr_reader :install

        # @return [Reporter]
        attr_reader :reporter

        # @return [#call]
        attr_reader :load

        # @return [#call]
        attr_reader :installer

        # @return [Numeric]
        attr_reader :quiet

        # @return [Numeric]
        attr_reader :slow

        # @return [Boolean]
        def loaded?
          load.call
          true
        rescue LoadError
          false
        end

        # @return [Boolean]
        def installed?
          start = now
          paths = announced { installer.call }
          # Bundler fixed the load path when it started, without the new gem.
          $LOAD_PATH.unshift(*(paths - $LOAD_PATH)) if defined?(Bundler)
          true
        rescue StandardError, LoadError => e
          give_up(e) if now - start > slow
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

        # @param error [Exception]
        # @return [void]
        def give_up(error)
          remember
          reporter.note("rugged could not be installed (#{error.class}), so dota uses git, which is slower. To try again: gem install rugged")
        end

        # @return [Float]
        def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        # @return [String] what a failure is remembered for
        def circumstances = "#{RUBY_ENGINE} #{RUBY_VERSION} #{RUBY_PLATFORM}, dota #{VERSION}\n"

        # @return [Boolean]
        def failed_before? = File.file?(memo) && File.read(memo) == circumstances

        # @return [void]
        def remember
          FileUtils.mkdir_p(File.dirname(memo))
          File.write(memo, circumstances)
        rescue SystemCallError
          nil
        end

        # @return [void]
        # @raise [LoadError]
        def load_gem
          gem "rugged", VERSIONS
          require "rugged"
        end

        # What RubyGems prints would land among what dota prints.
        #
        # @return [Array<String>]
        def install_gem
          require "rubygems/dependency_installer"
          specs = Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) { Gem::DependencyInstaller.new(document: []).install("rugged", VERSIONS) }
          Gem.clear_paths
          specs.flat_map(&:full_require_paths)
        end
      end
    end
  end
end
