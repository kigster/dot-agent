# frozen_string_literal: true

require "inquirex"
require "tty-prompt"

module Dot
  module Agent
    module Configure
      # Asks which configurations to start from (`flows`), then what to take from
      # the shipped one and which agents to install, and returns the {Answers}.
      #
      # Each question is one list to pick from, with the last answers marked. The
      # blocks are not written down here: a list holds the {Block}s of one kind,
      # worded from their {Topics} entries. Inquirex holds the order, and skips
      # the bundled skills when the bundled source is dropped.
      #
      # | flow    | the blocks                     | agents           |
      # | :------ | :----------------------------- | :--------------- |
      # | manual  | asked, at a terminal           | asked            |
      # | curated | kept as shipped                | none, as shipped |
      # | minimal | dropped                        | none             |
      #
      # An answer given in the answers file wins over all three, and its block is
      # not offered. The manual flow offers the saved answers as its defaults, and
      # takes them without asking under `-y`. The other flows are {Starting}
      # configurations: they have no blocks to pick, and ask only for the agents
      # they do not name.
      class Questionnaire
        # @return [Array<String>] the flows that ask about no block
        UNATTENDED = (Flows::NAMES - ["manual"]).freeze

        # @return [String] the step that asks for the agents
        AGENTS = "agents"

        # @return [String] the step that asks which kept sources lose their filters
        UNFILTERED = "unfiltered"

        # @return [Hash{String => String}] each step, in order, and what it asks
        QUESTIONS = {
          "sources" => "Which sources do you want?",
          UNFILTERED => "Which of these should install everything they offer, without the filters dot-agent ships?",
          "skills" => "Which of dot-agent's own skills do you want?",
          "executables" => "Which command-line tools do you want?",
          AGENTS => "Which coding agents do you use?"
        }.freeze

        # @return [Integer] the most lines a list shows at once
        PAGE = 15

        # @param blocks [Array<Block>]
        # @param topics [Topics]
        # @param prompt [#multi_select, #warn, nil] asks at a terminal; nil when there is none
        def initialize(blocks:, topics:, prompt:)
          @blocks = blocks
          @topics = topics
          @prompt = prompt
        end

        # Asks which configurations to start from, until they go together.
        #
        # @param saved [Answers] the last run's answers, whose flows are marked
        # @return [Array<String>] some of {Flows::NAMES}
        # @raise [UsageError] when there is no terminal
        # @raise [Interrupt] when the person cancels
        def flows(saved:)
          menu = Flows::NAMES.to_h { [topics.title(it), it] }
          marked = saved.flows
          loop do
            picked = pick("Which configurations do you want to start from? Several are combined.", menu, marked:, min: 1, per_page: menu.size)
            fault = Flows.fault(picked)
            return picked unless fault

            prompt.warn(fault)
            marked = picked
          end
        end

        # Asks which coding agents to install.
        #
        # @param saved [Answers] the last run's answers, whose agents are the default
        # @return [Array<String>]
        # @raise [UsageError] when there is no terminal
        # @raise [Interrupt] when the person cancels
        def agents(saved:)
          menu = topics.agent_names.to_h { ["#{it}: #{topics.purpose("agents", it)}", it] }
          pick(QUESTIONS.fetch(AGENTS), menu, marked: saved.agents.to_a)
        end

        # @param flow [String] manual, curated or minimal
        # @param given [Answers] the answers file
        # @param saved [Answers] the last run's answers, the defaults
        # @param yes [Boolean] take each default instead of asking
        # @return [Answers]
        # @raise [UsageError] when a question must be asked and there is no terminal
        # @raise [Interrupt] when the person cancels
        def call(flow:, given:, saved:, yes: false)
          asked = flow == "manual" && !yes
          defaults = blocks.to_h { [it.id, default(it, flow, saved)] }
          choices = {}
          engine = Inquirex::Engine.new(definition)
          until engine.finished? || (step = engine.current_step_id.to_s) == AGENTS
            choices.merge!(answered(step, choices, given: given.choices, defaults:, asked:))
            engine.answer(choices.filter_map { |id, choice| id if choice == "drop" })
          end
          Answers.new(flows: [flow], choices:, agents: given.agents || (asked ? agents(saved:) : unasked_agents(flow, saved)))
        end

        private

        # @return [Array<Block>]
        attr_reader :blocks

        # @return [Topics]
        attr_reader :topics

        # @return [#multi_select, #warn, nil]
        attr_reader :prompt

        # @param block [Block]
        # @param flow [String]
        # @param saved [Answers]
        # @return [String] keep, unfilter or drop, when nothing else says
        def default(block, flow, saved)
          { "curated" => "keep", "minimal" => "drop" }.fetch(flow) { saved.choice(block) || "keep" }
        end

        # @param flow [String]
        # @param saved [Answers]
        # @return [Array<String>]
        def unasked_agents(flow, saved) = flow == "manual" ? saved.agents.to_a : []

        # @param step [String] one of {QUESTIONS}, but not the agents
        # @param choices [Hash{String => String}] what the steps before it chose
        # @param given [Hash{String => String}] the answers file's
        # @param defaults [Hash{String => String}]
        # @param asked [Boolean] whether a person is asked
        # @return [Hash{String => String}] block id => choice
        def answered(step, choices, given:, defaults:, asked:)
          return unfiltered(choices, given:, defaults:, asked:) if step == UNFILTERED

          settled, open = blocks.select { it.kind == step }.partition { given.key?(it.id) }
          kept = open.reject { defaults.fetch(it.id) == "drop" }
          kept = pick_blocks(step, open, marked: kept) if asked && open.any?
          settled.to_h { [it.id, given.fetch(it.id)] }.merge(open.to_h { [it.id, kept.include?(it) ? "keep" : "drop"] })
        end

        # @param choices [Hash{String => String}]
        # @param given [Hash{String => String}]
        # @param defaults [Hash{String => String}]
        # @param asked [Boolean]
        # @return [Hash{String => String}] the kept sources that lose their filters
        def unfiltered(choices, given:, defaults:, asked:)
          open = blocks.select { it.filtered && choices[it.id] == "keep" && !given.key?(it.id) }
          chosen = open.select { defaults.fetch(it.id) == "unfilter" }
          chosen = pick_blocks(UNFILTERED, open, marked: chosen) if asked && open.any?
          chosen.to_h { [it.id, "unfilter"] }
        end

        # @param step [String]
        # @param offered [Array<Block>]
        # @param marked [Array<Block>]
        # @return [Array<Block>]
        def pick_blocks(step, offered, marked:)
          pick(QUESTIONS.fetch(step), offered.to_h { ["#{it.name}: #{topics.purpose(it.kind, it.name)}", it] }, marked:)
        end

        # @param question [String]
        # @param menu [Hash{String => Object}]
        # @param marked [Array<Object>] what is chosen when the question opens
        # @param options [Hash] others of `multi_select`
        # @return [Array<Object>]
        def pick(question, menu, marked:, **options)
          default = menu.values.each_index.select { marked.include?(menu.values[it]) }.map { it + 1 }
          options = { per_page: [menu.size, PAGE].min, **options }
          options[:default] = default if default.any?
          asking { prompt.multi_select(question, menu, **options) }
        end

        # @return [Inquirex::Definition] the steps of {QUESTIONS}; each is answered with what has been dropped
        def definition
          ids = QUESTIONS.keys
          Inquirex.define(id: "dot-agent-configure", version: "2.0.0") do
            start ids.first.to_sym
            ids.each_with_index do |id, index|
              following = ids[index + 1]
              ask(id.to_sym) do
                type :multi_enum
                skip_if contains(:sources, "sources/bundled") if id == "skills"
                transition to: following.to_sym if following
              end
            end
          end
        end

        # @yield the question
        # @return [Object] the answer
        # @raise [UsageError] when there is nobody to ask, or the input ends
        # @raise [Interrupt] when the person cancels
        def asking
          raise UsageError, "nobody at a terminal to answer: pass --flow (any but manual), --answers FILE, or -y" unless prompt

          yield
        rescue ::TTY::Reader::InputInterrupt
          raise Interrupt
        rescue EOFError
          raise UsageError, "the input ended before every question was answered, so nothing was written; " \
                            "pass --flow (any but manual), --answers FILE, or -y"
        end
      end
    end
  end
end
