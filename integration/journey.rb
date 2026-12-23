# frozen_string_literal: true

require_relative "clean_room"
require_relative "world"

module Integration
  # One step: a title, and a body that runs with the {World} as `self`.
  #
  # @!attribute [r] title
  #   @return [String]
  # @!attribute [r] body
  #   @return [Proc]
  Step = Data.define(:title, :body)

  # A user's whole life with dota, one step after the other on the same two
  # machines. After every step it checks that no file the user made was lost.
  #
  # To add a step, write `integration/steps/<name>.rb` and put its name in {STEPS}:
  #
  # @example integration/steps/version.rb
  #   Integration::Journey.step "version prints a version" do
  #     expect "it is a number", desk.dota("version").match?(/\A\d/)
  #   end
  class Journey
    # @return [Array<String>] the steps, in the order they run; each builds on the ones before
    STEPS = %w[
      generate configure install reinstall invalid_configuration commit push
      clone pull refresh edited_skill catch_up recorded_commits
      pull_past_manifest dropped_commit gather purge concept hooks remove
    ].freeze

    # Called by a file in `integration/steps`.
    #
    # @param title [String]
    # @yield the body, with the {World} as `self`
    # @return [Step]
    def self.step(title, &body) = @step = Step.new(title:, body:)

    # @return [Array<Step>]
    # @raise [RuntimeError] when a file defines no step
    def self.steps
      STEPS.map do |name|
        @step = nil
        load File.join(__dir__, "steps", "#{name}.rb")
        @step || raise("integration/steps/#{name}.rb defines no step")
      end
    end

    # @param room [CleanRoom]
    # @param steps [Array<Step>]
    def initialize(room:, steps: self.class.steps)
      @room = room
      @steps = steps
    end

    # @return [void]
    # @raise [CleanRoom::Failure] naming the step that broke or could not run, and why; no step runs after it
    def call
      world = World.new(room:)
      steps.each.with_index(1) do |step, number|
        room.out.puts("\n# #{number}/#{steps.size} #{step.title}")
        world.instance_exec(&step.body)
        world.expect("every file the user made is as they left it", world.lost.empty?, because: world.lost.join(", "))
      rescue CleanRoom::Failure => e
        raise CleanRoom::Failure, "#{step.title}: #{e.message}"
      rescue StandardError => e
        raise CleanRoom::Failure, "#{step.title}: #{e.class}: #{e.message} (#{e.backtrace&.first})"
      end
    end

    private

    # @return [CleanRoom]
    attr_reader :room

    # @return [Array<Step>]
    attr_reader :steps
  end
end
