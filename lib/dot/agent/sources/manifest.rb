# frozen_string_literal: true

require "fileutils"
require "json"

module Dot
  module Agent
    class Sources
      # The record of what this installer put where: every path it linked or
      # copied, and the owner it did that for. Only the record knows which of
      # today's leftovers this installer is entitled to take back.
      class Manifest
        # @param file [String] manifest.json
        # @return [Manifest] what the file says, or an empty record when it is missing
        # @raise [ConfigError] when the file is a link, or not a record this installer wrote:
        #   pruning trusts it, so a damaged one stops the run rather than steering a delete
        def self.load(file)
          SafePath.reject_link!(file)
          data = File.file?(file) ? JSON.parse(File.read(file)) : {}
          raise ConfigError, damaged(file) unless well_formed?(data)

          new(file, data.merge(%w[paths fingerprints intended].to_h { [it, respelled(data.fetch(it, {}))] }))
        rescue JSON::ParserError
          raise ConfigError, damaged(file)
        end

        # @param file [String]
        # @return [String] the refusal, with the way out
        def self.damaged(file)
          "#{file} is not a manifest dota wrote; to start over, move #{File.dirname(file)} aside and install again"
        end
        private_class_method :damaged

        # A record made through a linked home directory names each path as it
        # was spelled then. Compared with the paths of this run, everything in
        # it would read as somebody else's.
        #
        # @param section [Hash{String => String}] keyed by path
        # @return [Hash{String => String}] the same, each directory spelled the way the filesystem does
        def self.respelled(section)
          section.transform_keys { File.join(SafePath.real(File.dirname(it)), File.basename(it)) }
        end
        private_class_method :respelled

        # @param data [Object] the parsed file
        # @return [Boolean] an object whose three sections are each an object of strings or booleans
        def self.well_formed?(data)
          data.is_a?(Hash) && SECTIONS.all? { data.fetch(it, {}).is_a?(Hash) } &&
            data.fetch("paths", {}).values.all?(String) && %w[fingerprints intended].all? { data.fetch(it, {}).values.all?(String) }
        end

        # @return [Array<String>] the sections a manifest may hold
        SECTIONS = %w[paths fingerprints intended checkouts].freeze

        # @param file [String] where {#save} writes
        # @param data [Hash] the parsed manifest
        def initialize(file, data = {})
          @file = file
          @data = data
        end

        # @return [Hash{String => String}] dest => owner
        def paths = data.fetch("paths", {})

        # @param dest [String]
        # @return [String, nil] who installed it
        def owner(dest) = paths[dest]

        # @param dest [String]
        # @param owner [String]
        # @return [void]
        def record(dest, owner)
          (data["paths"] ||= {})[dest] = owner
          (data["fingerprints"] ||= {})[dest] = SafePath.fingerprint(dest)
          data["intended"]&.delete(dest)
        end

        # Saved before dest is written: a run killed after that and before
        # {#record} would leave a copy that reads as edited.
        #
        # @param dest [String]
        # @param owner [String]
        # @param fingerprint [String] what dest is about to hold
        # @return [void]
        def intend(dest, owner, fingerprint)
          (data["paths"] ||= {})[dest] = owner
          (data["intended"] ||= {})[dest] = fingerprint
          save
        end

        # Whether `dest` is still exactly what this installer put there, or was
        # putting there when it was killed, and so is its to replace or remove.
        #
        # @param dest [String]
        # @return [Boolean]
        def unchanged?(dest)
          recorded = %w[fingerprints intended].filter_map { data.dig(it, dest) }
          return false unless owner(dest) && recorded.any?

          recorded.include?(SafePath.fingerprint(dest))
        end

        # @return [Hash{String => Boolean}] source name => whether this installer made its staging directory
        def checkouts = data["checkouts"] ||= {}

        # Every recorded path must sit directly in skills/ or plugins/, or the
        # prune that trusts this record could be steered anywhere on disk.
        #
        # @param skills [String]
        # @param plugins [String]
        # @return [void]
        # @raise [ConfigError] for an entry anywhere else
        def contain!(skills, plugins)
          roots = [skills, plugins].map { canonical(it) }
          paths.each_key do |dest|
            inside = roots.include?(canonical(File.dirname(dest))) && File.basename(dest) == File.basename(File.expand_path(dest))
            next if inside && SafePath.name?(File.basename(dest))

            raise ConfigError, "#{file} records #{dest}, outside #{skills} and #{plugins}; " \
                               "to start over, move #{File.dirname(skills)} aside and install again"
          end
        end

        # @param dest [String]
        # @return [void]
        def forget(dest)
          data["paths"]&.delete(dest)
          data["fingerprints"]&.delete(dest)
          data["intended"]&.delete(dest)
        end

        # @return [Hash{String => Integer}] owner => how many paths it holds
        def owners = paths.values.tally

        # @return [void]
        def save
          FileUtils.mkdir_p(File.dirname(file))
          SafePath.write_atomically(file, JSON.pretty_generate(data))
        end

        private

        # @return [String]
        attr_reader :file

        # @return [Hash]
        attr_reader :data

        # @param dir [String]
        # @return [String] the directory as the filesystem spells it, when it exists
        def canonical(dir) = File.exist?(dir) ? File.realpath(dir) : File.expand_path(dir)
      end
    end
  end
end
