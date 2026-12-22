# frozen_string_literal: true

require "inquirex"
require "tty-prompt"

module Dot
  module Agent
    module Configure
      # Asks which configuration to start from (`flow`), then walks the
      # blocks of the shipped one and the agents, and returns the {Answers}.
      #
      # The questions are not written down here: there is one per {Block},
      # worded from its {Topics} entry, and one multiple choice for the
      # agents the topics file knows. Inquirex holds the order, and skips the
      # bundled skills when the bundled source is dropped.
      #
      # | flow    | each block                     | agents           |
      # | :------ | :----------------------------- | :--------------- |
      # | manual  | asked, at a terminal           | asked            |
      # | curated | kept as shipped                | none, as shipped |
      # | minimal | dropped                        | none             |
      #
      # An answer given in the answers file wins over all three. The manual
      # flow offers the saved answers as its defaults, and takes them without
      # asking under `-y`. The other flows are {Starting} configurations: they
      # have no blocks to walk, and ask only for the agents they do not name.
      class Questionnaire
        # @return [Array<String>] the flows, in the order the first question offers them
        FLOWS = [*Starting::NAMES, "minimal", "curated", "manual"].freeze

        # @return [Array<String>] the flows that ask about no block
        UNATTENDED = (FLOWS - ["manual"]).freeze

        # @return [String] the step that asks for the agents
        AGENTS = "agents"

        # @return [Hash{String => String}] how each choice reads at the terminal
        LABELS = { "keep" => "keep it as it is", "unfilter" => "remove its filters and install everything it offers",
                   "drop" => "drop it" }.freeze

        # @param blocks [Array<Block>]
        # @param topics [Topics]
        # @param prompt [#select, #multi_select, nil] asks at a terminal; nil when there is none
        def initialize(blocks:, topics:, prompt:)
          @blocks = blocks
          @topics = topics
          @prompt = prompt
        end

        # Asks which configuration to start from.
        #
        # @param saved [Answers] the last run's answers, whose flow is the default
        # @return [String] one of {FLOWS}
        # @raise [UsageError] when there is no terminal
        # @raise [Interrupt] when the person cancels
        def flow(saved:)
          default = FLOWS.index(saved.flow) || 0
          menu = FLOWS.to_h { [topics.title(it), it] }
          asking { prompt.select("Which configuration do you want to start from?", menu, default: default + 1, per_page: menu.size) }
        end

        # Asks which coding agents to install.
        #
        # @param saved [Answers] the last run's answers, whose agents are the default
        # @return [Array<String>]
        # @raise [UsageError] when there is no terminal
        # @raise [Interrupt] when the person cancels
        def agents(saved:) = ask_agents(saved_default(AGENTS, saved))

        # @param flow [String] manual, curated or minimal
        # @param given [Answers] the answers file
        # @param saved [Answers] the last run's answers, the defaults
        # @param yes [Boolean] take each default instead of asking
        # @return [Answers]
        # @raise [UsageError] when a question must be asked and there is no terminal
        # @raise [Interrupt] when the person cancels
        def call(flow:, given:, saved:, yes: false)
          collected = collect(given_answers(given), flow:, saved:, asking: flow == "manual" && !yes)
          Answers.new(flow:, choices: collected.except(AGENTS), agents: collected.fetch(AGENTS, []))
        end

        private

        # @return [Array<Block>]
        attr_reader :blocks

        # @return [Topics]
        attr_reader :topics

        # @return [#select, #multi_select, nil]
        attr_reader :prompt

        # @param given [Answers]
        # @return [Hash{String => Object}] step id => answer
        def given_answers(given) = given.agents.nil? ? given.choices : given.choices.merge(AGENTS => given.agents)

        # @param given [Hash{String => Object}]
        # @param how [Hash] flow:, saved: and asking:, for {#answer}
        # @return [Hash{String => Object}] step id => answer, for every step not skipped
        def collect(given, **how)
          engine = Inquirex::Engine.new(definition)
          until engine.finished?
            id = engine.current_step_id.to_s
            engine.answer(given.fetch(id) { answer(id, **how) })
          end
          engine.answers.transform_keys(&:to_s)
        end

        # A step the answers file left open.
        #
        # @param id [String]
        # @param flow [String]
        # @param saved [Answers]
        # @param asking [Boolean] whether a person is asked
        # @return [Object]
        def answer(id, flow:, saved:, asking:)
          case flow
          when "curated" then id == AGENTS ? [] : "keep"
          when "minimal" then id == AGENTS ? [] : "drop"
          else
            default = saved_default(id, saved)
            asking ? ask(id, default) : default
          end
        end

        # @param id [String]
        # @param saved [Answers]
        # @return [Object] the saved answer, else keep (no agents for the agents step)
        def saved_default(id, saved)
          return saved.agents || [] if id == AGENTS

          saved.choices.fetch(id, "keep")
        end

        # @param id [String]
        # @param default [Object]
        # @return [Object]
        def ask(id, default)
          return ask_agents(default) if id == AGENTS

          block = blocks.find { it.id == id }
          question = "#{block.name} (#{block.noun}): #{topics.purpose(block.kind, block.name)}"
          asking { prompt.select(question, block.choices.to_h { [LABELS.fetch(it), it] }, default: block.choices.index(default) + 1) }
        end

        # @param default [Array<String>]
        # @return [Array<String>]
        def ask_agents(default)
          names = topics.agent_names
          choices = names.to_h { ["#{it}: #{topics.purpose("agents", it)}", it] }
          marked = default.map { names.index(it) + 1 }
          asking { prompt.multi_select("Which coding agents do you use?", choices, **({ default: marked } if marked.any?)) }
        end

        # @return [Inquirex::Definition] one step per block, then the agents
        def definition
          ids = blocks.map(&:id) + [AGENTS]
          kinds = blocks.to_h { [it.id, it.kind] }
          Inquirex.define(id: "dot-agent-configure", version: "1.0.0") do
            start ids.first.to_sym
            ids.each_with_index do |id, index|
              following = ids[index + 1]
              ask(id.to_sym) do
                type id == AGENTS ? :multi_enum : :enum
                skip_if equals(:'sources/bundled', "drop") if kinds[id] == "skills"
                transition to: following.to_sym if following
              end
            end
          end
        end

        # @yield the question
        # @return [Object] the answer
        # @raise [UsageError] when there is nobody to ask, or the terminal closes
        # @raise [Interrupt] when the person cancels
        def asking
          raise UsageError, "nobody at a terminal to answer: pass --flow (any but manual), --answers FILE, or -y" unless prompt

          yield
        rescue ::TTY::Reader::InputInterrupt
          raise Interrupt
        rescue EOFError
          raise UsageError, "the terminal closed before every question was answered, so nothing was written; " \
                            "pass --flow curated or minimal, --answers FILE, or -y"
        end
      end
    end
  end
end
