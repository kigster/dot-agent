# frozen_string_literal: true

require "find"
require "rubygems/package"
require "zlib"

module Integration
  # Who may read a gem, in the archive and once installed. RubyGems gives each
  # installed file the permissions the archive holds, so one that only its owner
  # could read when the gem was built breaks it for every other user.
  class Permissions
    # @return [Integer] read, for everybody
    READ = 0o444

    # @return [Integer] read and execute, or enter, for everybody
    ENTER = 0o555

    # @param artifact [String] a .gem
    # @param executables [Array<String>] which of its files must be executable, besides the gem's commands
    def initialize(artifact:, executables: [])
      package = Gem::Package.new(artifact)
      @artifact = artifact
      @executables = executables | package.spec.executables.map { File.join(package.spec.bindir, it) }
    end

    # @return [Array<String>] each entry of the archive somebody could not use, with its mode
    def packaged
      faults = []
      File.open(artifact, "rb") do |file|
        Gem::Package::TarReader.new(file).seek("data.tar.gz") do |data|
          Zlib::GzipReader.wrap(data) do |unzipped|
            Gem::Package::TarReader.new(unzipped).each { faults << fault(it.full_name, it.header.mode, it.directory?) unless it.symlink? }
          end
        end
      end
      faults.compact
    end

    # @param directory [String] the installed gem
    # @return [Array<String>] each file and folder in it somebody could not use, with its mode
    def installed(directory)
      Find.find(directory).reject { File.symlink?(it) }.filter_map do |path|
        stat = File.stat(path)
        fault(path == directory ? "." : path.delete_prefix("#{directory}/"), stat.mode, stat.directory?)
      end
    end

    private

    # @return [String]
    attr_reader :artifact

    # @return [Array<String>]
    attr_reader :executables

    # @param name [String]
    # @param mode [Integer]
    # @param directory [Boolean]
    # @return [String, nil]
    def fault(name, mode, directory)
      needed = directory || executables.include?(name) ? ENTER : READ
      format("%<name>s is %<mode>04o", name:, mode: mode & 0o777) unless mode & needed == needed
    end
  end
end
