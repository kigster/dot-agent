# frozen_string_literal: true

require "csv"

module Dot
  module Agent
    module SharedFiles
      # A sorted CSV of dota's, one row a line.
      class Rows
        # @param columns [Array<String>] the header
        def initialize(columns)
          @header = CSV.generate_line(columns).chomp
          @size = columns.size
        end

        # @param _before [String, nil]
        # @param after [String, nil] nil when it was deleted, which its readers allow: the next install writes it again
        # @return [Boolean] whether every line could be a row of dota's. The file's own reader checks what is in them
        def ours?(_before, after)
          return true if after.nil?

          lines = after.lines(chomp: true)
          rows = CSV.parse(after)
          lines.first == header && rows.size == lines.size && rows.all? { it.size == size }
        rescue CSV::MalformedCSVError
          false
        end

        # git's `union` merge, by row. A row both sides changed is there twice
        # afterwards, which the readers of these files know how to settle.
        #
        # @param base [String]
        # @param here [String]
        # @param there [String]
        # @return [String] sorted as dota sorts it, so that the next install has nothing to rewrite
        def merge(base, here, there)
          base, here, there = [base, here, there].map { it.lines(chomp: true) - [header] }
          rows = (here & there) | (here - base) | (there - base)
          [header, *rows.sort_by { CSV.parse_line(it) }].map { "#{it}\n" }.join
        end

        private

        # @return [String]
        attr_reader :header

        # @return [Integer] how many columns a row has
        attr_reader :size
      end
    end
  end
end
