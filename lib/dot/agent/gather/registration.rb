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
        # Works out the new text before anything is copied, so a file that
        # cannot be edited stops the run while there is nothing to undo.
        #
        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param planned [Array<Candidate>] what is about to be copied
        # @raise [ConfigError] when the sources cannot be added to the file as it is written
        def initialize(paths:, reporter:, planned:)
          @paths = paths
          @reporter = reporter
          @vault = Vault.new(profile: paths.profile)
          @before = read
          document = YAML.safe_load(before)
          @entries = missing(Array(document["sources"]), planned)
          @after = entries.empty? ? before : ConfigurationText.new(before).add_sources(entries)
          @configuration = validate!(YAML.safe_load(after))
        end

        # @param dry_run [Boolean]
        # @return [void]
        # @raise [ConfigError] when somebody changed the file in the meantime
        def call(dry_run:)
          return if entries.empty?

          names = entries.map { it["name"] }.join(", ")
          return reporter.ok("#{names} would be added to the configuration's sources") if dry_run

          write
          reporter.ok("added #{names} to the configuration's sources; `dota install` installs them")
        end

        # Says which of these `install` will leave out all the same, because the
        # source that reads their folder was narrowed.
        #
        # @param items [Array<Candidate>] those that are, or will be, in src/vendor
        # @return [void]
        def filtered(items)
          known = configuration.known_agents
          items.group_by { |item| readers(item) }.each do |sources, left_out|
            blocked = left_out.reject { |item| sources.any? { it.wants?(item.kind.to_s, item.name) && (known.empty? || it.for_any?(known)) } }
            next if blocked.empty?

            reporter.warn("`install` will leave out #{blocked.map(&:name).join(", ")}: #{sources.map { "#{it.name} #{reason(it, blocked.first.kind)}" }.join(", and ")}")
          end
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Vault]
        attr_reader :vault

        # @return [String] the configuration as it was read
        attr_reader :before

        # @return [String] the same with the entries
        attr_reader :after

        # @return [Array<Hash{String => String}>] the sources to add
        attr_reader :entries

        # @return [Sources::Configuration] what {#after} says
        attr_reader :configuration

        # @return [String]
        def read = File.read(file, encoding: Encoding::UTF_8)

        # @param item [Candidate]
        # @return [Array<Sources::Source>] the sources that read the folder it goes to
        def readers(item)
          folder = item.kind == :skills ? Vault.folder(:skills) : "#{Vault.folder(:plugins)}/#{item.vendor.name}"
          configuration.sources.select { reads?(it.type, it.local, item.kind.to_s, folder) }
        end

        # @param source [Sources::Source]
        # @param kind [Symbol]
        # @return [String] why it leaves something out
        def reason(source, kind) = source.filter_summary(kind.to_s)&.then { "has #{it}" } || "is only for some agents, none of which your configuration lists"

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
        def covered?(sources, type, local) = sources.any? { reads?(it["type"], it["local"], type, local) }

        # @param type [String] of a source
        # @param local [String, nil] the folder it reads
        # @param wanted [String] "skills" or "plugins"
        # @param folder [String]
        # @return [Boolean] whether it finds what is in the folder
        def reads?(type, local, wanted, folder)
          type == wanted && !local.nil? && (local == folder || (type == "skills" && folder.start_with?("#{local}/")))
        end

        # @param name [String]
        # @param sources [Array<Hash>]
        # @return [String] name, or name with a number when a source has it
        def free_name(name, sources)
          taken = sources.map { it["name"].downcase }
          [name, *(2..).lazy.map { "#{name}-#{it}" }.first(sources.size + 1)].find { !taken.include?(it) }
        end

        # @param document [Hash]
        # @return [Sources::Configuration]
        # @raise [ConfigError]
        def validate!(document)
          ConfigurationSchema.new(paths.config_schema).validate!(document)
          Sources.validate(document)
        end

        # @return [void]
        # @raise [ConfigError]
        def write
          raise ConfigError, "#{file} changed while gathering, and was left as it is; run it again to add the sources" unless read == before

          backup = BackupName.free(file)
          FileUtils.cp(file, backup, preserve: true)
          mode = File.stat(file).mode & 0o7777
          SafePath.write_atomically(file, after)
          File.chmod(mode, file)
          reporter.note("saved the configuration that was there as #{File.basename(backup)}")
        end
      end
    end
  end
end
