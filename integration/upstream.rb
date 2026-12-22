# frozen_string_literal: true

require "fileutils"

module Integration
  # Somebody else's repository of skills, which a configuration names as a
  # source. It is a directory here, and git clones it like any address.
  class Upstream
    # @param room [CleanRoom]
    def initialize(room:)
      @room = room
    end

    # @return [String] its address
    def address = room.path("upstream")

    # Commits files, creating the repository the first time.
    #
    # @param files [Hash{String => String, nil}] each path and its text; nil deletes it
    # @return [void]
    def publish(files)
      room.run("git", "init", "--quiet", address) unless File.directory?(File.join(address, ".git"))
      files.each do |relative, text|
        file = File.join(address, relative)
        next FileUtils.rm(file) unless text

        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, text)
      end
      room.run("git", "-C", address, "add", "--all")
      room.run("git", "-C", address, "commit", "--quiet", "-m", "Publish skills")
    end

    private

    # @return [CleanRoom]
    attr_reader :room
  end
end
