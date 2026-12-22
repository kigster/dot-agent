# frozen_string_literal: true

require "fileutils"
require "yaml"

module Dot
  module Agent
    class Gather
      # Makes sure the configuration has a source for everything in
      # `src/vendor`: one for all the skills, which are found at any depth, and
      # one for each vendor's plugins, which are only looked for directly in a
      # source's folder. It goes by what is in the profile, so a run that was
      # stopped after copying is completed by the next.
      class Registration
        # @param paths [Paths]
        # @param reporter [Reporter]
        def initialize(paths:, reporter:)
          @paths = paths
          @reporter = reporter
          @vault = Vault.new(profile: paths.profile)
        end

        # @param planned [Array<Candidate>] what is, or in a dry run would be, copied
        # @param dry_run [Boolean]
        # @return [void]
        # @raise [ConfigError] when the sources cannot be added to the file as it is written; it is untouched then
        def call(planned:, dry_run:)
          text = File.read(file, encoding: Encoding::UTF_8)
          document = YAML.safe_load(text)
          entries = missing(Array(document["sources"]), planned)
          return if entries.empty?

          added = ConfigurationText.new(text).add_sources(entries)
          validate!(YAML.safe_load(added))
          names = entries.map { it["name"] }.join(", ")
          return reporter.ok("#{names} would be added to the configuration's sources") if dry_run

          write(added)
          reporter.ok("added #{names} to the configuration's sources; `dota install` installs them")
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Vault]
        attr_reader :vault

        # @return [String]
        def file = paths.config_file

        # @param sources [Array<Hash>] those the configuration has
        # @param planned [Array<Candidate>]
        # @return [Array<Hash{String => String}>] the entries it lacks
        def missing(sources, planned)
          skills, plugins = planned.partition { it.kind == :skills }
          wanted = []
          wanted << ["vendor-skills", "skills", Vault.folder(:skills)] if skills.any? || vault.skills?
          vendors = (vault.plugin_vendors + plugins.map { it.vendor.name }).uniq.sort
          wanted += vendors.map { ["vendor-plugins-#{it}", "plugins", "#{Vault.folder(:plugins)}/#{it}"] }
          wanted.reject { |_, type, local| covered?(sources, type, local) }
                .each_with_object([]) { |(name, type, local), entries| entries << entry(free_name(name, sources + entries), type, local) }
        end

        # @param name [String]
        # @param type [String]
        # @param local [String]
        # @return [Hash{String => String}]
        def entry(name, type, local) = { "name" => name, "type" => type, "local" => local }

        # @param sources [Array<Hash>]
        # @param type [String]
        # @param local [String]
        # @return [Boolean] whether a source reads that folder already
        def covered?(sources, type, local)
          sources.select { it["type"] == type && it["local"] }.any? do |source|
            local == source["local"] || (type == "skills" && local.start_with?("#{source["local"]}/"))
          end
        end

        # @param name [String]
        # @param sources [Array<Hash>]
        # @return [String] name, or name with a number when a source has it
        def free_name(name, sources)
          taken = sources.map { it["name"].downcase }
          [name, *(2..).lazy.map { "#{name}-#{it}" }.first(sources.size + 1)].find { !taken.include?(it) }
        end

        # @param document [Hash]
        # @return [void]
        # @raise [ConfigError]
        def validate!(document)
          ConfigurationSchema.new(paths.config_schema).validate!(document)
          Sources.validate(document)
        end

        # @param text [String]
        # @return [void]
        def write(text)
          backup = BackupName.free(file)
          FileUtils.cp(file, backup, preserve: true)
          mode = File.stat(file).mode & 0o7777
          SafePath.write_atomically(file, text)
          File.chmod(mode, file)
          reporter.note("saved the configuration that was there as #{File.basename(backup)}")
        end
      end
    end
  end
end
