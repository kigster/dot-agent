# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # Turns one raw `sources:` entry into a {Source}, refusing anything the
      # installer will not guess its way past. Every refusal here is a typo
      # whose quiet outcome, nothing installed or everything installed, looks
      # enough like success to go unnoticed, so it stops the run instead.
      module SourceParser
        module_function

        # @param hash [Hash] the raw YAML entry
        # @return [Source]
        # @raise [ConfigError]
        def parse(hash)
          name = checked_name(hash["name"])
          checked_paths(hash, name)
          Vocabulary.reject_unknown_keys(hash, Vocabulary::SOURCE_KEYS, "#{name}: keys nothing reads")
          type = checked_type(hash, name)

          refuse_adoption_keys(hash, name) if type == "framework"
          plugins = rules(hash, name, "plugins")
          if plugins.any? && !Vocabulary::ADOPTERS.include?(type)
            raise ConfigError, "#{name}: include_plugins and exclude_plugins mean nothing on a type: #{type} source, " \
                               "which installs no plugin bundles"
          end

          targeting = targeting(hash, name)
          Source.new(name:, type:, local: hash["local"], bundled: hash["bundled"], repo: origin(hash, name, type), path: hash["path"],
                     install: command_for(hash, name, type), adopt: adoption(hash, name, type),
                     skill_filters: rules(hash, name, "skills"), plugin_filters: plugins,
                     agents: targeting[:include], exclude_agents: targeting[:exclude], clock: FilterClock.new)
        end

        # @param hash [Hash]
        # @param name [String]
        # @return [String] one of {Vocabulary::TYPES}
        # @raise [ConfigError] when type: is missing or names nothing the installer implements
        def checked_type(hash, name)
          types = Vocabulary::TYPES.join(", ")
          raise ConfigError, "#{name}: type: is missing; it is one of #{types}" unless hash.key?("type")

          type = hash["type"]
          raise ConfigError, "#{name}: type: #{type.inspect} is not one of #{types}" unless Vocabulary::TYPES.include?(type)

          type
        end

        # A source's name becomes its directory in staging and its owner in
        # the manifest, so it is one plain path component.
        #
        # @param name [Object]
        # @return [String]
        # @raise [ConfigError]
        def checked_name(name)
          return name if name.is_a?(String) && name.match?(Vocabulary::NAME) && !Vocabulary::RESERVED_NAMES.include?(name.downcase)

          raise ConfigError, "source name #{name.inspect}: letters, digits, `.`, `_` and `-` only, starting with a letter, " \
                             "digit or `_`, and not #{Vocabulary::RESERVED_NAMES.join(" or ")}"
        end

        # `path:` is joined under the checkout, `local:` under the profile's
        # src/, so each must stay below the directory it is joined to.
        #
        # @param hash [Hash]
        # @param name [String]
        # @return [void]
        # @raise [ConfigError]
        def checked_paths(hash, name)
          %w[path local].each do |key|
            next unless hash.key?(key)
            next if SafePath.relative?(hash[key])

            raise ConfigError, "#{name}: #{key}: #{hash[key].inspect} must be a relative path with no `.` or `..` parts"
          end
          return unless hash.key?("local") && !hash["local"].start_with?("src/")

          raise ConfigError, "#{name}: local: #{hash["local"].inspect} must be under the profile's src/"
        end

        # The `include_<kind>`/`exclude_<kind>` rules for one kind, compiled, in
        # the order the file lists them.
        #
        # A source may set both, and then order is the whole meaning:
        #
        #   include_plugins: /.*/
        #   exclude_plugins: /\Aruby-lsp\z/
        #
        # takes everything except ruby-lsp, and swapping the two lines takes
        # only ruby-lsp. YAML preserves the order its keys are written in, which
        # is why this reads them off the entry rather than asking for each by
        # name.
        #
        # @param hash [Hash] the raw YAML entry
        # @param name [String]
        # @param kind [String] "skills" or "plugins"
        # @return [Array<Array(Symbol, Regexp)>] `[:include, /re/]` pairs, in file order
        # @raise [ConfigError] when a key has no pattern
        def rules(hash, name, kind)
          keys = %w[include exclude].map { "#{it}_#{kind}" }

          hash.keys.map(&:to_s).select { keys.include?(it) }.map do |key|
            re = Pattern.compile(hash[key], name, key)
            raise ConfigError, "#{name}: #{key} has no pattern — give it one, or drop the key" if re.nil? || hash[key].empty?

            [key.start_with?("include") ? :include : :exclude, re]
          end
        end

        # `agents:` and `exclude_agents:` as lists of names. A list rather than
        # a pattern because these are names from a fixed, short, declared set,
        # and a typo in one should be caught by the run that reads it rather
        # than quietly matching nothing.
        #
        # @param hash [Hash] the raw YAML entry
        # @param name [String]
        # @return [Hash{Symbol => Array<String>, nil}]
        # @raise [ConfigError] when both are set
        def targeting(hash, name)
          include_list = names(hash, name, "agents")
          exclude_list = names(hash, name, "exclude_agents")
          raise ConfigError, "#{name}: agents and exclude_agents are both set; a source may use one or the other" if include_list && exclude_list

          { include: include_list, exclude: exclude_list }
        end

        # @param hash [Hash] the raw YAML entry
        # @param name [String]
        # @param key [String]
        # @return [Array<String>, nil] nil when the key is not there
        # @raise [ConfigError] when it is not a non-empty list of different names
        def names(hash, name, key)
          return nil unless hash.key?(key)

          value = hash[key]
          raise ConfigError, "#{name}: #{key} has nothing after it; give it a list of names, or drop the key to mean every agent" if value.nil?
          raise ConfigError, "#{name}: #{key} must be a list of names, got #{value.inspect}" unless value.is_a?(Array)
          raise ConfigError, "#{name}: #{key} is empty — leave it out to mean every agent" if value.empty?

          wrong = value.reject { Vocabulary.tool_name?(it) }
          raise ConfigError, "#{name}: #{key} must be a list of names, without white space or `/`, got #{wrong.first.inspect}" unless wrong.empty?
          raise ConfigError, "#{name}: #{key} names #{value.tally.key(value.tally.values.max)} more than once" unless value.uniq == value

          value
        end

        # A framework installs wherever it pleases and dota adopts nothing
        # from it, so every key that narrows what a source hands over would be
        # read by nobody. Refused by presence, a bare `path:` included, because
        # the schema refuses by presence too and the two must agree.
        #
        # @param hash [Hash] the raw YAML entry
        # @param name [String]
        # @return [void]
        # @raise [ConfigError] when the entry carries any of {Vocabulary::ADOPTION_KEYS}
        def refuse_adoption_keys(hash, name)
          present = hash.keys.map(&:to_s) & Vocabulary::ADOPTION_KEYS
          return if present.empty?

          raise ConfigError, "#{name}: a type: framework source adopts nothing, so #{present.join(", ")} would be ignored"
        end

        # A source is fetched by cloning a repository or by running a command,
        # and never by both. Naming the wrong one for the type is a typo whose
        # quiet outcome is a key nobody reads, so it stops the run.
        #
        # @param hash [Hash]
        # @param name [String]
        # @param type [String]
        # @return [String, nil]
        # @raise [ConfigError]
        def origin(hash, name, type)
          return in_place(hash, name, type) if hash.key?("local") || hash.key?("bundled")
          return address(hash, name) unless Vocabulary::RUNNERS.include?(type)
          raise ConfigError, "#{name}: a type: #{type} source is fetched by `install:`, so `repo:` would be ignored" if hash.key?("repo")

          nil
        end

        # @param hash [Hash]
        # @param name [String]
        # @return [String] what to clone
        # @raise [ConfigError] when there is none
        def address(hash, name)
          repo = hash.fetch("repo") { raise ConfigError, "#{name}: missing repo" }
          raise ConfigError, "#{name}: repo: must be the address of a git repository, got #{repo.inspect}" unless Vocabulary.line?(repo)

          repo
        end

        # A bundled or profile-local source is read where it already is, so it
        # has no repository, no command and no `path:` inside one.
        #
        # @param hash [Hash]
        # @param name [String]
        # @param type [String]
        # @return [nil] there is no repository
        # @raise [ConfigError]
        def in_place(hash, name, type)
          raise ConfigError, "#{name}: bundled: and local: name two different places; pick one" if hash.key?("bundled") && hash.key?("local")

          extra = %w[repo path install adopt].select { hash.key?(it) }
          raise ConfigError, "#{name}: a #{hash.key?("local") ? "local" : "bundled"} source is read in place, so #{extra.join(", ")} would be ignored" if extra.any?

          if hash.key?("bundled")
            raise ConfigError, "#{name}: bundled: must be true; leave the source out to install none of the gem's skills" unless hash["bundled"] == true
            raise ConfigError, "#{name}: a bundled source is type: skills, the only kind the gem ships" unless type == "skills"
          elsif !Vocabulary::PLACERS.include?(type)
            raise ConfigError, "#{name}: a local source is type: #{Vocabulary::PLACERS.join(", ")}, not #{type}"
          end
          nil
        end

        # The command line a command or framework source runs. Both need one,
        # and a source that clones has no use for one.
        #
        # @param hash [Hash]
        # @param name [String]
        # @param type [String]
        # @return [String, nil] nil for a source that clones
        # @raise [ConfigError] when a runner has none, or a cloner names one
        def command_for(hash, name, type)
          value = hash["install"]
          unless Vocabulary::RUNNERS.include?(type)
            raise ConfigError, "#{name}: `install:` only runs on a type: command or framework source, and this is type: #{type}" if hash.key?("install")

            return nil
          end
          raise ConfigError, "#{name}: type: #{type} needs an `install:` command to run" if value.to_s.strip.empty?
          raise ConfigError, "#{name}: install: must be a command line, got #{value.inspect}" unless Vocabulary.line?(value)

          value
        end

        # What a source is allowed to contribute. One command can write both a
        # plugin bundle and loose skills, and wanting only one half of that is
        # a normal thing to want, so it is a list rather than a type.
        #
        # @param hash [Hash]
        # @param name [String]
        # @param type [String]
        # @return [Array<String>]
        # @raise [ConfigError]
        def adoption(hash, name, type)
          return Vocabulary::ADOPTABLE.dup unless hash.key?("adopt")
          raise ConfigError, "#{name}: `adopt:` means nothing on a type: #{type} source, which only ever installs skills" unless Vocabulary::ADOPTERS.include?(type)

          list = hash["adopt"]
          raise ConfigError, "#{name}: adopt: has nothing after it; give it a list, or drop the key to mean both" if list.nil?
          raise ConfigError, "#{name}: adopt: must be a list of #{Vocabulary::ADOPTABLE.join(" and ")}, got #{list.inspect}" unless list.is_a?(Array)

          unknown = list - Vocabulary::ADOPTABLE
          raise ConfigError, "#{name}: adopt: #{unknown.join(", ")} — expected #{Vocabulary::ADOPTABLE.join(" or ")}" unless unknown.empty?
          raise ConfigError, "#{name}: adopt: is empty — delete the source instead of asking it for nothing" if list.empty?
          raise ConfigError, "#{name}: adopt: says one thing more than once" unless list.uniq == list

          list
        end
      end
    end
  end
end
