# frozen_string_literal: true

require "inquirex"
require "tty-prompt"

module Dot
  module Agent
    class Generator
      # Turns a flow, an answers file and, for the custom flow, a person at a
      # terminal into the configuration a new profile starts with.
      #
      # The questions are not written down here: there is one per source in
      # configuration.example.yml, asked by its name, and one for the
      # example's `executables:`. So the curated profile is the example as it
      # ships, and a source added to the example is offered by the next
      # `generate` without anyone remembering to add a question.
      #
      # | flow    | asks                     | a question nobody answers |
      # | :------ | :----------------------- | :------------------------ |
      # | curated | nothing                  | yes                       |
      # | custom  | each question, at a TTY  | yes                       |
      # | minimal | nothing                  | no                        |
      #
      # An answers file sets any question for any flow, and lets the custom
      # flow run without a terminal.
      class Questionnaire
        # @return [Array<String>] the flows, the default first
        FLOWS = %w[curated custom minimal].freeze

        # @return [String] the question for the example's executables, which has no source name
        EXECUTABLES = "executables"

        # @param example [Hash] configuration.example.yml, parsed
        # @param prompt [#yes?, #select, nil] asks at a terminal; nil when there is none
        def initialize(example:, prompt:)
          @example = example
          @prompt = prompt
        end

        # @param flow [String, nil] nil reads it from the answers, or asks at a terminal
        # @param answers [Hash] a parsed answers file: `flow:` and question => true or false
        # @param yes [Boolean] take each default instead of asking
        # @return [Hash] the configuration document
        # @raise [UsageError] when a question must be asked and there is no terminal
        # @raise [ConfigError] for an unknown flow, question or answer
        def call(flow:, answers: {}, yes: false)
          flow = choose_flow(flow || answers["flow"], yes:)
          configuration(collect(flow, checked(answers.except("flow")), yes:))
        end

        # @return [Array<String>] every question, in the order asked
        def questions = sources.map { it.fetch("name") } + (tools.any? ? [EXECUTABLES] : [])

        private

        # @return [Hash]
        attr_reader :example

        # @return [#yes?, #select, nil]
        attr_reader :prompt

        # @return [Array<Hash>] the example's sources
        def sources = example.fetch("sources", [])

        # @return [Array<Hash>] the example's executables
        def tools = example.fetch(EXECUTABLES, [])

        # @param flow [String, nil]
        # @param yes [Boolean]
        # @return [String]
        # @raise [ConfigError, UsageError]
        def choose_flow(flow, yes:)
          flow ||= yes ? FLOWS.first : ask { prompt.select("Which profile?", FLOWS) }
          raise ConfigError, "flow: #{flow.inspect} is not one of #{FLOWS.join(", ")}" unless FLOWS.include?(flow)

          flow
        end

        # @param given [Hash]
        # @return [Hash{String => Boolean}]
        # @raise [ConfigError]
        def checked(given)
          unknown = given.keys - questions
          raise ConfigError, "answers: #{unknown.join(", ")}: expected flow or one of #{questions.join(", ")}" if unknown.any?

          bad = given.reject { |_, value| [true, false].include?(value) }
          raise ConfigError, "answers: #{bad.keys.join(", ")} must be true or false" if bad.any?

          given
        end

        # Inquirex walks the questions in order; each answer comes from the
        # file, the person at the terminal (custom flow only), or the default.
        #
        # @param flow [String]
        # @param given [Hash{String => Boolean}]
        # @param yes [Boolean]
        # @return [Hash{String => Boolean}]
        def collect(flow, given, yes:)
          return {} if questions.empty?

          engine = Inquirex::Engine.new(definition(flow))
          until engine.finished?
            step = engine.current_step
            engine.answer(given.fetch(engine.current_step_id.to_s) { answer(step, asking: flow == "custom" && !yes) })
          end
          engine.answers.transform_keys(&:to_s)
        end

        # @param step [Inquirex::Node]
        # @param asking [Boolean]
        # @return [Boolean]
        def answer(step, asking:)
          return step.default unless asking

          ask { prompt.yes?(step.question, default: step.default) }
        end

        # @param flow [String]
        # @return [Inquirex::Definition] one yes-or-no step per question
        def definition(flow)
          keys = questions
          labels = keys.to_h { [it, label(it)] }
          default_yes = flow != "minimal"
          Inquirex.define(id: "dot-agent-profile-#{flow}", version: "1.0.0") do
            start keys.first.to_sym
            keys.each_with_index do |key, index|
              following = keys[index + 1]
              confirm(key.to_sym) do
                question labels.fetch(key)
                default default_yes
                transition to: following.to_sym if following
              end
            end
          end
        end

        # @param key [String]
        # @return [String] the question as asked
        def label(key)
          return "Install #{tools.map { it.fetch("name") }.join(", ")}?" if key == EXECUTABLES

          source = sources.find { it.fetch("name") == key }
          where = if source["bundled"] then "the skills that ship with dot-agent"
                  elsif source["local"] then "whatever you add to the profile's #{source["local"]}"
                  else source["repo"] || source["install"]
                  end
          "Install #{key}, #{where}?"
        end

        # @param choices [Hash{String => Boolean}]
        # @return [Hash] the example, less what was declined
        def configuration(choices)
          example.merge("sources" => sources.select { choices[it.fetch("name")] },
                        EXECUTABLES => choices[EXECUTABLES] ? tools : [])
        end

        # @yield the question
        # @return [Object] the answer
        # @raise [UsageError] when there is nobody to ask
        # @raise [Interrupt] when the person cancels
        def ask
          raise UsageError, "nobody at a terminal to answer: pass --flow curated or minimal, --answers FILE, or --yes" unless prompt

          yield
        rescue ::TTY::Reader::InputInterrupt, EOFError
          raise Interrupt
        end
      end
    end
  end
end
