# frozen_string_literal: true

module Dot
  module Agent
    # Which parts of an install a run covers, from the three-state selectors
    # `--[no-]skills`, `--[no-]plugins` and `--[no-]agents-md`:
    #
    # - none given: everything
    # - `--x` (one or more): only those parts
    # - `--no-x` (one or more): everything except those parts
    # - both kinds at once: a {Conflict}
    #
    # Everything that belongs to no selectable part (context, bin, the source
    # fetch, the gems) is the `:core`: it is in every run except one narrowed
    # with `--x`. The copier and the linker ask {#include?} and nothing else.
    #
    # @example
    #   selection = Dot::Agent::Selection.from_flags(agents_md: true)
    #   selection.include?(:agents_md) #=> true
    #   selection.include?(:core)      #=> false
    class Selection
      # The parts a selector can name, in the order they are reported.
      PARTS = %i[skills plugins agents_md].freeze

      # The part every row no selector names belongs to.
      CORE = :core

      class << self
        # @return [Selection] every part
        def everything = new(mode: :except, parts: [])

        # @param parts [Array<Symbol, String>] some of {PARTS}
        # @return [Selection] those parts and nothing else
        # @raise [UsageError] when a part is not one of {PARTS}
        def only(*parts) = new(mode: :only, parts:)

        # @param parts [Array<Symbol, String>] some of {PARTS}
        # @return [Selection] every part but those
        # @raise [UsageError] when a part is not one of {PARTS}
        def except(*parts) = new(mode: :except, parts:)

        # @param flags [Hash{Symbol => Boolean, nil}] the command's options; a
        #   part's key is true for `--x`, false for `--no-x`, nil or absent for neither
        # @return [Selection]
        # @raise [Conflict] when some parts are selected and others left out
        def from_flags(flags)
          on = PARTS.select { flags[it] == true }
          off = PARTS.select { flags[it] == false }
          if on.any? && off.any?
            raise Conflict, "#{flag_list(on)} selects parts and #{flag_list(off, "--no-")} leaves parts out; " \
                            "use one kind or the other"
          end

          on.any? ? only(*on) : except(*off)
        end

        # @param parts [Array<Symbol>]
        # @param prefix [String]
        # @return [String] the parts as the flags that name them
        def flag_list(parts, prefix = "--") = parts.map { "#{prefix}#{it.to_s.tr("_", "-")}" }.join(" ")
      end

      # @param mode [Symbol] :only or :except
      # @param parts [Array<Symbol, String>] some of {PARTS}
      # @raise [UsageError] when a part is not one of {PARTS}
      def initialize(mode:, parts:)
        unknown = parts.map(&:to_sym) - PARTS
        raise UsageError, "cannot select #{unknown.join(", ")}" if unknown.any?

        @mode = mode
        @parts = parts.map(&:to_sym).freeze
        freeze
      end

      # @param part [Symbol] one of {PARTS}, or {CORE}
      # @return [Boolean] whether this run covers it
      def include?(part) = mode == :only ? parts.include?(part) : !parts.include?(part)

      # @param candidates [Array<Symbol>]
      # @return [Boolean] whether this run covers at least one of them
      def any?(*candidates) = candidates.map { include?(it) }.any?

      # @return [Boolean] whether the run covers anything besides AGENTS.md;
      #   the source fetch, the shared folder links and the gems need it
      def environment? = any?(CORE, :skills, :plugins)

      # @return [Boolean] whether no selector narrowed the run
      def everything? = mode == :except && parts.empty?

      # @return [String] how the run was narrowed, for a report line
      def to_s
        return "everything" if everything?

        list = self.class.flag_list(parts)
        mode == :only ? "only #{list}" : "everything except #{list}"
      end

      private

      # @return [Symbol] :only or :except
      attr_reader :mode

      # @return [Array<Symbol>]
      attr_reader :parts
    end
  end
end
