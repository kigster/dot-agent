# frozen_string_literal: true

require "fileutils"
require "find"

module Dot
  module Agent
    class Removal
      # The files in a directory that a fresh checkout of the same commit would
      # not give back, byte for byte. It does not ask git which files matter,
      # so whatever keeps one out of `git status` (an ignore rule, a clean
      # filter, a flag in the index, a repository inside the repository) makes
      # no difference.
      #
      # @example
      #   Dot::Agent::Removal::Strays.new(directory: profile, checkout: scratch).call # => ["context/token.md"]
      class Strays
        # @return [Regexp] what git puts in place of `$Id$` in a file with the `ident` attribute
        IDENT = /\$Id: \h{40,64} \$/n

        # @param directory [String]
        # @param checkout [String] the fresh one
        def initialize(directory:, checkout:)
          @directory = File.realpath(directory)
          @checkout = checkout
        end

        # @return [Array<String>] their paths, relative to the directory; a repository inside it is one path, with a `/`
        # @raise [ConfigError] when a file or folder cannot be read
        def call
          found = []
          Find.find(directory, ignore_error: false) do |path|
            next if path == directory

            relative = path.delete_prefix("#{directory}/")
            Find.prune if relative == ".git"
            if repository?(path)
              found << "#{relative}/"
              Find.prune
            end
            found << relative unless folder?(path) || given_back?(path, File.join(checkout, relative))
          end
          found.sort
        rescue SystemCallError => e
          raise ConfigError, "could not read all of #{directory}: #{e.message}"
        end

        private

        # @return [String]
        attr_reader :directory

        # @return [String]
        attr_reader :checkout

        # @param path [String]
        # @return [Boolean]
        def folder?(path) = File.lstat(path).directory?

        # @param path [String]
        # @return [Boolean] whether it is a folder with a `.git` of its own, a submodule's included
        def repository?(path) = folder?(path) && (File.exist?(File.join(path, ".git")) || File.symlink?(File.join(path, ".git")))

        # @param path [String] anything but a folder
        # @param copy [String] its place in the fresh checkout
        # @return [Boolean]
        def given_back?(path, copy)
          return File.symlink?(copy) && File.readlink(path) == File.readlink(copy) if File.symlink?(path)
          return false unless File.lstat(path).file? && File.file?(copy) && !File.symlink?(copy)

          FileUtils.identical?(path, copy) || text(path) == text(copy)
        end

        # Line endings and an expanded `$Id$` are git's own doing, and losing them loses nothing.
        #
        # @param path [String]
        # @return [String]
        def text(path)
          body = File.binread(path)
          body.include?("\0") ? body : body.gsub("\r\n", "\n").gsub(IDENT, "$Id$")
        end
      end
    end
  end
end
