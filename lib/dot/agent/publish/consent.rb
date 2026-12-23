# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Asks before the profile goes to a repository dota did not create, or one
      # that is there comes here. `-y` agrees to a blank one, and to a clone. It does not agree to an overwrite, nor to
      # a repository that may be public: those need a person at a terminal.
      class Consent
        # @param reporter [Reporter]
        # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
        # @param yes [Boolean] `-y`
        def initialize(reporter:, prompt:, yes:)
          @reporter = reporter
          @prompt = prompt
          @yes = yes
        end

        # @param target [Target]
        # @return [Boolean]
        # @raise [UsageError] when `-y` would do and nobody can be asked
        # @raise [ConfigError] when only a person can agree and there is none
        # @raise [Interrupt] when the person cancels
        def given?(target)
          return true if target.missing

          warn_of_doubt(target)
          target.occupant ? overwrite?(target) : push?(target)
        end

        # @param target [Target] a repository that holds a profile
        # @return [Boolean] whether to clone it
        # @raise [UsageError] when nobody can be asked
        # @raise [Interrupt] when the person cancels
        def clone?(target)
          return true if yes
          raise UsageError, "#{target.display} is a dot-agent profile already; pass -y to clone it. Nothing was changed" unless prompt

          asked("#{target.display} is a dot-agent profile already. Clone it to this machine?", default: true)
        end

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [#yes?, nil]
        attr_reader :prompt

        # @return [Boolean]
        attr_reader :yes

        # @param target [Target]
        # @return [Boolean]
        def push?(target)
          return true if yes && !target.doubt
          raise UsageError, "#{target.display} exists and is blank; pass -y to push there without being asked. Nothing was changed" unless prompt || target.doubt

          person!(target)
          asked("#{target.display} exists and is blank#{", and dota cannot tell whether it is private" if target.doubt}. Push your profile there?", default: !target.doubt)
        end

        # @param target [Target]
        # @return [Boolean]
        def overwrite?(target)
          occupant = target.occupant
          reporter.warn("#{target.display} is not blank, and it is not a dot-agent profile: it has #{occupant.problems.join(" and ")}")
          person!(target)
          at = ", now at #{occupant.commit[0, 12]}," unless occupant.commit.empty?
          reporter.note("a force push replaces everything on its branch #{occupant.branch}#{at} and that history is lost; other branches and tags stay")
          asked("Overwrite #{target.display} with your profile#{", though dota cannot tell whether it is private" if target.doubt}?", default: false)
        end

        # @param target [Target]
        # @return [void]
        def warn_of_doubt(target)
          reporter.warn("cannot tell whether #{target.slug || target.display} is public: #{target.doubt}") if target.doubt
        end

        # @param target [Target]
        # @return [void]
        # @raise [ConfigError]
        def person!(target)
          raise ConfigError, "run this at a terminal to decide about #{target.display}; -y does not. Nothing was changed" unless prompt
        end

        # @param question [String]
        # @param default [Boolean]
        # @return [Boolean] the answer; no when the input ended, since nobody agreed
        # @raise [Interrupt]
        def asked(question, default:)
          prompt.yes?(question, default:)
        rescue ::TTY::Reader::InputInterrupt
          raise Interrupt
        rescue EOFError
          reporter.warn("the input ended before you answered")
          false
        end
      end
    end
  end
end
