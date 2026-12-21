# frozen_string_literal: true

require "yaml"

module Dot
  module Agent
    module Configure
      # One `dota configure` that writes the configuration: it collects the
      # answers (from the file, the flow, the saved defaults, or the person),
      # shapes the shipped configuration with them, validates the result,
      # writes it, saves the answers, rewrites the tools section of the
      # profile's AGENTS.md, then offers the editor. It never commits.
      class Walk
        # @return [String] the comment at the top of the saved answers
        SAVED_HEADER = "# The answers the last `dota configure` was given; the next one offers them as defaults.\n"

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param prompt [#select, #multi_select, #yes?, nil] asks at a terminal; nil when there is none
        # @param editor [#call] opens the written file in the editor and validates it; given `with:`
        def initialize(paths:, reporter:, prompt:, editor:)
          @paths = paths
          @reporter = reporter
          @prompt = prompt
          @editor = editor
          @example = YAML.safe_load_file(paths.example_config)
          @topics = Topics.load(paths.topics)
          @blocks = Blocks.from(example:, skills: Blocks.skills_in(paths.skills_source))
        end

        # @param flow [String, nil]
        # @param answers [String, nil] a file of answers, or a whole configuration
        # @param yes [Boolean] take every default, and open the editor without asking
        # @param with [String, nil] the editor to open
        # @param dry_run [Boolean] ask and check, then print the configuration instead of writing it
        # @return [void]
        # @raise [UsageError] when nobody can answer and nothing says how to proceed
        # @raise [ConfigError] when an answer is wrong, or the configuration would not validate
        def call(flow: nil, answers: nil, yes: false, with: nil, dry_run: false)
          unattended! unless prompt || yes || flow || answers
          given = answers ? AnswersFile.read(answers) : {}
          chosen = AnswersFile.whole_configuration?(given) ? nil : collect(flow:, given:, yes:)
          configuration = chosen ? shaper.call(chosen) : given
          validate!(configuration)
          return preview(configuration) if dry_run

          write(configuration, (chosen unless shipped?(flow:, given:, yes:)))
          more_sections(yes:, with:)
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [#select, #multi_select, #yes?, nil]
        attr_reader :prompt

        # @return [#call]
        attr_reader :editor

        # @return [Hash] configuration.example.yml, parsed
        attr_reader :example

        # @return [Topics]
        attr_reader :topics

        # @return [Array<Block>]
        attr_reader :blocks

        # @return [void]
        # @raise [UsageError]
        def unattended!
          raise UsageError, "nobody at a terminal to answer the questions: pass -y to take the shipped configuration, " \
                            "--flow curated or minimal, or --answers FILE"
        end

        # @return [Shaper]
        def shaper = Shaper.new(example:, blocks:, topics:)

        # `-y` with no flow takes the shipped configuration rather than
        # answering, so it leaves the answers a custom walk saved alone.
        #
        # @param flow [String, nil]
        # @param given [Hash]
        # @param yes [Boolean]
        # @return [Boolean]
        def shipped?(flow:, given:, yes:) = yes && flow.nil? && !given.key?("flow")

        # @param flow [String, nil]
        # @param given [Hash]
        # @param yes [Boolean]
        # @return [Answers]
        # @raise [ConfigError, UsageError]
        def collect(flow:, given:, yes:)
          parsed = Answers.parse(given, blocks:, agents: topics.agent_names)
          Questionnaire.new(blocks:, topics:, prompt:).call(flow:, given: parsed, saved:, yes:)
        end

        # @return [Answers] what the last run saved; nothing when there is no file or it no longer fits
        def saved
          return Answers.none unless File.file?(paths.customizations)

          Answers.parse(AnswersFile.read(paths.customizations), blocks:, agents: topics.agent_names, strict: false)
        rescue ConfigError => e
          reporter.warn("ignoring the saved answers: #{e.message}")
          Answers.none
        end

        # @param configuration [Hash]
        # @return [void]
        # @raise [ConfigError] naming what the schema or the installer refuses
        def validate!(configuration)
          ConfigurationSchema.new(paths.config_schema).validate!(configuration)
          Sources.validate(configuration)
        end

        # @param configuration [Hash]
        # @return [void]
        def preview(configuration)
          reporter.note("dry run: nothing written; #{paths.config_file} would hold:")
          YAML.dump(configuration).each_line { reporter.say("    #{it.chomp}") }
        end

        # @param configuration [Hash]
        # @param chosen [Answers, nil] the answers to save; nil when the configuration came whole
        #   from a file, or -y took the shipped one
        # @return [void]
        def write(configuration, chosen)
          Writer.new(paths:, reporter:, extras: Extras.new(example:, agents: topics.agent_names)).call(configuration)
          File.write(paths.customizations, "#{SAVED_HEADER}#{YAML.dump(chosen.to_document)}") if chosen
          notes = ToolNotes.new(topics:).call(File.exist?(paths.additions) ? File.read(paths.additions) : "", configuration)
          File.write(paths.additions, notes) unless File.exist?(paths.additions) && File.read(paths.additions) == notes
        end

        # The configuration is written by now, so an editor that cannot be
        # found is a warning, not a failure.
        #
        # @param yes [Boolean]
        # @param with [String, nil]
        # @return [void]
        def more_sections(yes:, with:)
          return unless prompt
          return unless yes || asked { prompt.yes?("Add more sections in your editor?", default: false) }

          editor.call(with:)
        rescue UsageError => e
          reporter.warn("#{e.message}; the configuration is written, so open #{paths.config_file} yourself to add more")
        end

        # @yield the question
        # @return [Object] the answer
        # @raise [Interrupt] when the person cancels
        def asked
          yield
        rescue ::TTY::Reader::InputInterrupt, EOFError
          raise Interrupt
        end
      end
    end
  end
end
