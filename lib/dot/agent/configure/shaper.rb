# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Turns the shipped configuration and the {Answers} into the profile's
      # configuration: a dropped block leaves, an unfiltered source loses its
      # include_* and exclude_* keys, dropped bundled skills become the
      # bundled source's `exclude_skills`, and each chosen agent gets the
      # `exists` and `installer` lines of its {Topics} entry.
      class Shaper
        # @param example [Hash] configuration.example.yml, parsed
        # @param blocks [Array<Block>]
        # @param topics [Topics]
        def initialize(example:, blocks:, topics:)
          @example = example
          @blocks = blocks
          @topics = topics
        end

        # @param answers [Answers]
        # @return [Hash] the configuration document, keys in the example's order
        def call(answers)
          example.merge("agents" => answers.agents.to_a.map { topics.agent(it) },
                        "executables" => example.fetch("executables", []).select { kept?(answers, "executables", it) },
                        "sources" => example.fetch("sources", []).filter_map { source(answers, it) })
        end

        private

        # @return [Hash]
        attr_reader :example

        # @return [Array<Block>]
        attr_reader :blocks

        # @return [Topics]
        attr_reader :topics

        # @param answers [Answers]
        # @param kind [String]
        # @param entry [Hash]
        # @return [Boolean]
        def kept?(answers, kind, entry) = answers.choices.fetch("#{kind}/#{entry.fetch("name")}", "keep") != "drop"

        # @param answers [Answers]
        # @param entry [Hash] a source of the example
        # @return [Hash, nil] the source as configured; nil when dropped
        def source(answers, entry)
          case answers.choices.fetch("sources/#{entry.fetch("name")}", "keep")
          when "drop" then nil
          when "unfilter" then entry.except(*Blocks::FILTERS)
          else entry["bundled"] ? bundled(answers, entry) : entry
          end
        end

        # @param answers [Answers]
        # @param entry [Hash] the bundled source
        # @return [Hash, nil] it, less the dropped skills; nil when every skill is dropped
        def bundled(answers, entry)
          skills = blocks.select { it.kind == "skills" }
          dropped = skills.reject { kept?(answers, "skills", { "name" => it.name }) }.map(&:name)
          return entry if dropped.empty?
          return nil if dropped.size == skills.size

          names = "\\A(?:#{dropped.map { literal(it) }.join("|")})\\z"
          entry.merge("exclude_skills" => "/#{[shipped_exclusion(entry["exclude_skills"]), names].compact.join("|")}/")
        end

        # Skill names are letters, digits and `-`, which match themselves, so
        # they are written as they are and the file stays readable by hand.
        #
        # @param name [String]
        # @return [String] name, escaped only when it holds a character a pattern reads specially
        def literal(name) = name.match?(/\A[\w-]+\z/) ? name : Regexp.escape(name)

        # @param value [String, nil] the bundled source's own exclude_skills, as shipped
        # @return [String, nil] it as a group to join with the dropped names, its flags kept; nil when there is none
        def shipped_exclusion(value)
          return nil if value.nil?

          match = Sources::Pattern::SLASHED.match(value)
          return "(?:#{value})" unless match

          match[:flags].empty? ? "(?:#{match[:body]})" : "(?#{match[:flags]}:#{match[:body]})"
        end
      end
    end
  end
end
