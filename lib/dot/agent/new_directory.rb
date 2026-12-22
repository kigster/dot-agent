# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    # A directory a run is about to fill, and the way back when the run
    # fails: what was there is recorded when this is built, so {#remove}
    # leaves the disk as it was. A directory that did not exist goes, with the
    # parents made on the way; an empty one that did exist is emptied and gets
    # its mode back.
    #
    # A destination that holds anything, is a file or is a link when this is
    # built is never removed, so nothing that was there before the run is lost
    # to `rm_rf`. A file another process writes into the new directory while
    # the run is going does go with it.
    #
    # @example
    #   destination = Dot::Agent::NewDirectory.new(paths.profile)
    #   destination.create
    #   destination.remove # when a later step fails
    class NewDirectory
      # @param path [String]
      def initialize(path)
        @path = path
        @mode = File.stat(path).mode & 0o7777 if File.directory?(path)
        @parents = Parents.new(File.dirname(path)).tap(&:remember)
        @free = !File.symlink?(path) && (mode ? Dir.empty?(path) : !File.exist?(path))
      end

      # @return [Boolean] whether nothing was there, or an empty directory
      def free? = @free

      # Creates the directory, private to the user.
      #
      # @return [void]
      # @raise [SystemCallError] when it cannot be created
      def create
        FileUtils.mkdir_p(path)
        File.chmod(0o700, path)
      end

      # Undoes the run, with signals held so a second one cannot cut it short.
      #
      # @return [void]
      def remove
        return unless free?

        Checkout.shield { mode ? empty : FileUtils.rm_rf(path) && parents.remove }
      end

      private

      # @return [String]
      attr_reader :path

      # @return [Integer, nil] the directory's permissions before the run; nil when it did not exist
      attr_reader :mode

      # @return [Parents]
      attr_reader :parents

      # @return [void]
      def empty
        return unless File.directory?(path)

        FileUtils.rm_rf(Dir.children(path).map { File.join(path, it) })
        File.chmod(mode, path)
      end
    end
  end
end
