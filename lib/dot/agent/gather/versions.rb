# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # Whether two skills of one name are versions of one skill, and which
      # is the newer. Where neither can be told, a person is asked, so the doubt
      # goes that way: {.newest} answers nil.
      module Versions
        # @return [Float] how much of the longer SKILL.md two versions share, line by line
        ALIKE = 0.5

        module_function

        # @param copies [Array<Candidate>] of one name, no two the same
        # @return [Array(Candidate, String), nil] the newest and why; nil when they are not one skill, or it cannot be told
        def newest(copies)
          return unless copies.combination(2).all? { |one, other| same?(one, other) }

          copies, found = by_version(copies)
          found || by_main_file(copies) || by_files(copies)
        end

        # @param one [Candidate]
        # @param other [Candidate]
        # @return [Boolean] whether they are the same skill: from one vendor when both are known, else
        #   described with the same words, or mostly the same text
        def same?(one, other)
          return one.vendor.name == other.vendor.name if one.vendor.known && other.vendor.known

          described = one.metadata.description
          (!described.nil? && described == other.metadata.description) || alike?(one.metadata.main, other.metadata.main)
        end

        # @param one [String]
        # @param other [String]
        # @return [Boolean]
        def alike?(one, other)
          one, other = [one, other].map { |text| text.lines.map(&:strip).reject { it.empty? || it == "---" }.uniq }
          (one & other).size >= ALIKE * [one.size, other.size, 1].max
        end

        # @param copies [Array<Candidate>]
        # @return [Array(Array<Candidate>, Array(Candidate, String))] those still in question, and the answer or nil
        def by_version(copies)
          versions = copies.map { it.metadata.version }
          return [copies, nil] if versions.include?(nil) || versions.uniq.one?

          top = copies.select { it.metadata.version == versions.max }
          return [top, nil] unless top.one?

          [top, [top.first, "version #{versions.max} is newer than #{(versions - [versions.max]).max}"]]
        end

        # @param copies [Array<Candidate>]
        # @return [Array(Candidate, String), nil]
        def by_main_file(copies)
          return unless copies.map { it.metadata.main }.uniq.size == copies.size

          latest(copies, :main_time) { "its #{it.kind == :skills ? "SKILL.md" : "manifest"} was changed last" }
        end

        # @param copies [Array<Candidate>]
        # @return [Array(Candidate, String), nil]
        def by_files(copies) = latest(copies, :newest_time) { "its files were changed last" }

        # @param copies [Array<Candidate>]
        # @param time [Symbol]
        # @yield [Candidate] the latest
        # @yieldreturn [String] why it was taken
        # @return [Array(Candidate, String), nil] nil when two share the latest time
        def latest(copies, time)
          last = copies.map { it.metadata.public_send(time) }.max
          top = copies.select { it.metadata.public_send(time) == last }
          [top.first, "#{yield top.first}, on #{last.strftime("%Y-%m-%d %H:%M")}"] if top.one?
        end
        private_class_method :alike?, :by_version, :by_main_file, :by_files, :latest
      end
    end
  end
end
