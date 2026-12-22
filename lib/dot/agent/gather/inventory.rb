# frozen_string_literal: true

require "csv"
require "tempfile"

module Dot
  module Agent
    class Gather
      # The list the copies are made from: a CSV in the temporary directory,
      # readable by this user only, gone when the copying ends, however it ends.
      class Inventory
        # @return [Array<String>] the header
        COLUMNS = %w[path name kind vendor sha256 version modified real].freeze

        # One thing to copy.
        #
        # @!attribute [r] path
        #   @return [String]
        # @!attribute [r] name
        #   @return [String]
        # @!attribute [r] kind
        #   @return [Symbol]
        # @!attribute [r] vendor
        #   @return [Vendor::Answer]
        # @!attribute [r] sha256
        #   @return [String]
        # @!attribute [r] real
        #   @return [String]
        Row = Data.define(:path, :name, :kind, :vendor, :sha256, :real)

        # @param candidates [Array<Candidate>]
        # @yieldparam inventory [Inventory]
        # @return [Object] what the block returns
        def self.open(candidates)
          Tempfile.create(["dota-gather-", ".csv"]) do |file|
            file.set_encoding(Encoding::UTF_8)
            file.write(CSV.generate_line(COLUMNS), *candidates.map { CSV.generate_line(fields(it)) })
            file.flush
            yield new(file.path)
          end
        end

        # @param candidate [Candidate]
        # @return [Array<String, nil>]
        def self.fields(candidate)
          metadata = candidate.metadata
          [candidate.path, candidate.name, candidate.kind.to_s, candidate.vendor.name, candidate.sha256,
           metadata.version&.to_s, metadata.newest_time.utc.iso8601, candidate.real]
        end
        private_class_method :fields

        # @param file [String]
        def initialize(file)
          @file = file
        end

        # @return [String]
        attr_reader :file

        # @yieldparam row [Row]
        # @return [void]
        def each
          CSV.foreach(file, headers: true, encoding: Encoding::UTF_8) do |line|
            yield Row.new(path: line["path"], name: line["name"], kind: line["kind"].to_sym,
                          vendor: Vendor::Answer.new(name: line["vendor"], known: true), sha256: line["sha256"], real: line["real"])
          end
        end
      end
    end
  end
end
