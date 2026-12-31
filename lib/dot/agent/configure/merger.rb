# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Makes one configuration of several. An entry that more than one of them
      # has is in it once, and a source then installs what any of them wanted from
      # it. The profile's own sources go last, as in each of the configurations.
      class Merger
        # @return [Array<String>] the blocks that are lists of named entries
        LISTS = Extras::LISTS

        # @return [Regexp] a filter that lists whole names, as the shipped ones do: `/\A(one|two)\z/`
        NAMES = %r{\A/\\A(?:\((?<some>[\w|-]+)\)|(?<one>[\w-]+))\\z/\z}

        # @param documents [Array<Hash>] configurations, parsed
        # @return [Hash] the merged configuration
        # @raise [ConfigError] when two of them give one name to different things
        def call(documents)
          return documents.first if documents.one?

          LISTS.to_h { |list| [list, entries(documents.flat_map { it.fetch(list, []) })] }
               .then { |lists| documents.reduce(:merge).merge(lists) }
        end

        private

        # @param all [Array<Hash>]
        # @return [Array<Hash>] one for each name
        def entries(all)
          merged = all.group_by { it.fetch("name") }.map { |name, same| one(name, same.uniq) }
          merged.partition { !it.key?("local") }.flatten(1)
        end

        # @param name [String]
        # @param same [Array<Hash>] the different entries of that name
        # @return [Hash]
        # @raise [ConfigError]
        def one(name, same)
          return same.first if same.one?

          bare = same.map { it.except("include_skills", "include_plugins") }.uniq
          raise ConfigError, "#{name} is not the same in the configurations you picked, so they cannot be combined" unless bare.one?

          %w[include_skills include_plugins].reduce(same.first) do |entry, key|
            wanted = same.map { it[key] }.uniq
            wanted.include?(nil) ? entry.except(key) : entry.merge(key => either(wanted))
          end
        end

        # @param filters [Array<String>]
        # @return [String] a filter that admits what any of them does
        def either(filters)
          return filters.first if filters.one?

          names = filters.map { NAMES.match(it) }
          return "/\\A(#{names.flat_map { (it[:some] || it[:one]).split("|") }.uniq.join("|")})\\z/" if names.all?

          "/#{filters.map { body(it) }.join("|")}/"
        end

        # @param filter [String] `/re/`, `/re/i` or a bare `re`
        # @return [String] it as a group, its flags kept
        def body(filter)
          match = Sources::Pattern::SLASHED.match(filter)
          match ? "(?#{match[:flags]}:#{match[:body]})" : "(?:#{filter})"
        end
      end
    end
  end
end
