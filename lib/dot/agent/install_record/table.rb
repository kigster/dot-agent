# frozen_string_literal: true

require "csv"
require "fileutils"

module Dot
  module Agent
    class InstallRecord
      # The CSV form of the record: a header, then one line per {Row}, sorted
      # by path so a change to one skill is a small diff.
      module Table
        # @return [Array<String>] the header
        COLUMNS = %w[path kind sha256 target written_by].freeze

        # @return [Array<String>] the header from before `written_by`, when dota did not note which copies it found
        UNMARKED = COLUMNS.first(4).freeze

        module_function

        # @param file [String]
        # @param places [Places]
        # @return [Array<Row>] none when there is no file
        # @raise [ConfigError] when any line is not one dota writes: the record decides what is
        #   deleted, so a file that is wrong in one place is not trusted in another
        def read(file, places)
          return [] unless File.exist?(file)

          refuse!(file, 1) unless File.file?(file)
          header, *lines = CSV.parse(File.read(file, encoding: Encoding::UTF_8))
          refuse!(file, 1) unless [COLUMNS, UNMARKED].include?(header)
          if header == UNMARKED
            instructions = places.name(File.join(File.dirname(file), Copier::INSTRUCTIONS))
            lines = lines.map { marked(it, instructions) }
          end
          lines.each_with_index.with_object({}) { |(fields, index), seen| add(file, seen, places, fields, index + 2) }.values
        rescue CSV::MalformedCSVError => e
          refuse!(file, e.line_number)
        end

        # @param file [String]
        # @param rows [Array<Row>] sorted
        # @return [void]
        def write(file, rows)
          text = CSV.generate(encoding: Encoding::UTF_8) do |csv|
            csv << COLUMNS
            rows.each { csv << it.to_h.values_at(*COLUMNS.map(&:to_sym)) }
          end
          FileUtils.mkdir_p(File.dirname(file))
          SafePath.write_atomically(file, text)
        end

        # Only AGENTS.md is certain: dota never records one it did not write.
        #
        # @param fields [Array<String, nil>] a line from before `written_by`
        # @param instructions [String] how the record spells ~/.agents/AGENTS.md
        # @return [Array<String, nil>] the same with it; empty, which is refused, when it is not such a line
        def marked(fields, instructions)
          return [] unless fields.size == UNMARKED.size
          return [*fields, nil] unless fields[1] == "file"

          [*fields, fields[0] == instructions ? "dota" : "unknown"]
        end

        # @param file [String]
        # @param seen [Hash{String => Row}] the rows read so far
        # @param places [Places]
        # @param fields [Array<String, nil>]
        # @param line [Integer]
        # @return [void]
        # @raise [ConfigError]
        def add(file, seen, places, fields, line)
          row = Row.new(**COLUMNS.map(&:to_sym).zip(fields).to_h) if fields.size == COLUMNS.size
          refuse!(file, line) unless row&.valid? && !seen.key?(row.path) && (row.link? || places.owns?(row))

          seen[row.path] = row
        end

        # @param file [String]
        # @param line [Integer]
        # @return [void]
        # @raise [ConfigError] with the way out
        def refuse!(file, line)
          raise ConfigError, "#{file} is not an install record dota wrote (line #{line}); delete it and install again, " \
                             "and copies identical to their sources are recorded afresh"
        end
        private_class_method :marked, :add, :refuse!
      end
    end
  end
end
