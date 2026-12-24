# frozen_string_literal: true

module Dot
  module Agent
    class Libgit
      # The rugged gem, as RubyGems has it. Under Bundler, which knows only the
      # gems of a Gemfile, an installed rugged is found where RubyGems keeps it.
      class Library
        # @param versions [String] which ones will do
        # @param name [String]
        # @param path [Array<String>] the directories gems are in
        def initialize(versions, name: "rugged", path: Gem.path)
          @requirement = Gem::Requirement.new(versions)
          @name = name
          @path = path
        end

        # @return [Boolean] whether it is loaded now
        def load
          specification = newest or return false
          $LOAD_PATH.unshift(*(specification.full_require_paths - $LOAD_PATH))
          require name
          true
        rescue LoadError
          false
        end

        # What RubyGems prints would land among what dota prints.
        #
        # @return [void]
        # @raise [Gem::Exception] when it cannot be installed
        def install
          require "rubygems/dependency_installer"
          Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) { Gem::DependencyInstaller.new(document: []).install(name, requirement) }
        end

        private

        # @return [Gem::Requirement]
        attr_reader :requirement

        # @return [String]
        attr_reader :name

        # @return [Array<String>]
        attr_reader :path

        # Read from disk, since RubyGems remembers what was there when it
        # started. A gem whose extension was never built does not count.
        #
        # @return [Gem::Specification, nil]
        def newest
          path.flat_map { Dir.glob(File.join(it, "specifications", "#{name}-*.gemspec")) }.filter_map { Gem::Specification.load(it) }
              .select { it.name == name && requirement.satisfied_by?(it.version) && File.directory?(it.full_gem_path) && !it.missing_extensions? }
              .max_by(&:version)
        end
      end
    end
  end
end
