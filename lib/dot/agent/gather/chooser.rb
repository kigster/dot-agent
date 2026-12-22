# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # Picks one of several skills or plugins with the same name: identical
      # ones are one, of two versions the newer is taken and said, and anything
      # else is for a person to answer.
      class Chooser
        # A closed terminal reads as empty answers without end.
        #
        # @return [Integer] how many unusable answers are taken for no answer
        TRIES = 10

        # @param reporter [Reporter]
        # @param label [Sources::Labels]
        # @param prompt [#ask, nil]
        # @param dry_run [Boolean]
        def initialize(reporter:, label:, prompt:, dry_run:)
          @reporter = reporter
          @label = label
          @prompt = prompt
          @dry_run = dry_run
          @preferred = []
        end

        # @param copies [Array<Candidate>] one or more of one name
        # @return [Candidate, nil] nil when nobody could answer
        # @raise [Interrupt] when the question is cancelled
        def call(copies)
          copies = copies.group_by(&:sha256).values.map { |first, *same| first.with_copies(same) }
          return copies.first if copies.one?

          newest, why = Versions.newest(copies)
          return newest.tap { say(it, copies, why) } if newest

          favourites = copies.select { it.directories.intersect?(preferred) }
          return favourites.first.tap { say(it, copies, "you prefer #{label.tilde((it.directories & preferred).first)}") } if favourites.one?

          prompt ? ask(copies) : give_up(copies)
        end

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [Sources::Labels]
        attr_reader :label

        # @return [#ask, nil]
        attr_reader :prompt

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Array<String>] the directories a capital letter was answered for
        attr_reader :preferred

        # @param taken [Candidate]
        # @param copies [Array<Candidate>]
        # @param why [String]
        # @return [void]
        def say(taken, copies, why)
          others = (copies - [taken]).map { label.tilde(it.path) }
          reporter.note("#{taken.name}: taking #{label.tilde(taken.path)}, not #{others.join(" or ")}: #{why}")
        end

        # @param copies [Array<Candidate>]
        # @return [Candidate]
        # @raise [Interrupt]
        def ask(copies)
          options = ("a".."zz").first(copies.size).zip(copies).to_h
          what = copies.first.kind == :skills ? "skill" : "plugin"
          reporter.say
          reporter.say("#{copies.first.name} is there #{copies.size} times, and they differ:")
          options.each { |letter, copy| reporter.say("  #{letter}. #{label.tilde(copy.path)}#{also(copy)}") }
          reporter.say("  A capital letter also answers for every later #{what} from the same directory.")
          answer = answer("Which #{what} do you prefer to keep?", options.keys)
          options.fetch(answer.downcase).tap { preferred << it.directory if answer != answer.downcase }
        end

        # @param copy [Candidate]
        # @return [String] where else it is, for the end of its line
        def also(copy)
          copy.seen.drop(1).then { |paths| paths.any? ? " (the same as #{paths.map { label.tilde(it) }.join(" and ")})" : "" }
        end

        # @param question [String]
        # @param letters [Array<String>]
        # @return [String] one of the letters, in either case
        # @raise [Interrupt]
        def answer(question, letters)
          TRIES.times do
            given = prompt.ask(question).to_s.strip
            return given if letters.include?(given.downcase)

            reporter.warn("answer #{letters.join(" or ")}, or a capital letter")
          end
          raise Interrupt
        rescue ::TTY::Reader::InputInterrupt, EOFError
          raise Interrupt
        end

        # @param copies [Array<Candidate>]
        # @return [nil]
        def give_up(copies)
          paths = copies.map { label.tilde(it.path) }.join(" and ")
          return reporter.note("#{copies.first.name}: would ask which to keep, #{paths}") if dry_run

          reporter.bad("#{copies.first.name} not taken: #{paths} differ, and nobody is at a terminal to choose")
          nil
        end
      end
    end
  end
end
