# frozen_string_literal: true

require "time"

module Dot
  module Agent
    class Sources
      class Commits
        # The commit one source is at.
        #
        # @!attribute [r] source
        #   @return [String] its name in the configuration
        # @!attribute [r] repo
        #   @return [String] its address when this was recorded, passwords masked
        # @!attribute [r] commit
        #   @return [String]
        # @!attribute [r] recorded_at
        #   @return [String] when a machine chose this commit, in UTC
        Row = Data.define(:source, :repo, :commit, :recorded_at) do
          # @return [Integer] the last second a row can have: dota reads years of four digits only
          def self.last = Time.utc(9999, 12, 31, 23, 59, 59).to_i

          # @param previous [Row, nil] the row this one replaces. It is always
          #   later than that, whatever the clock says, or a row from a machine
          #   whose clock runs ahead would win over every one after it. Only
          #   after a row of the {.last} second is it as late, and not later.
          # @param now [Time]
          # @return [Row]
          def self.after(previous, source:, repo:, commit:, now: Time.now)
            at = [now.to_i, *(previous.time.to_i + 1 if previous)].max.clamp(..last)
            new(source:, repo:, commit:, recorded_at: Time.at(at).utc.iso8601)
          end

          # @return [Array<String>] its columns, in the order of the file
          def to_a = [source, repo, commit, recorded_at]

          # @return [Time]
          def time = Time.iso8601(recorded_at)

          # @return [Boolean] whether dota could have written it
          def valid?
            return false unless source.to_s.match?(Vocabulary::NAME) && commit.to_s.match?(/\A(\h{40}|\h{64})\z/)

            repo.to_s.match?(/\A[^\x00-\x1f]+\z/) && recorded_at.to_s.match?(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ\z/) && !time.nil?
          rescue ArgumentError
            false
          end

          # @param other [Source]
          # @return [Boolean] whether it is about that source, where it is fetched from now
          def for?(other) = source == other.name && repo == Agent::Checkout.mask(other.repo)
        end
      end
    end
  end
end
