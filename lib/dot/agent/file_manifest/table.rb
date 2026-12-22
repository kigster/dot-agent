# frozen_string_literal: true

require "csv"

module Dot
  module Agent
    class FileManifest
      # Reads the CSV.
      #
      # Two machines that both changed it are merged by git's `union` driver,
      # which keeps the lines of both. So a path may have several rows, rows
      # may be out of order, and the header may come twice: none of that is damage.
      module Table
        # @return [Array<String>] the header
        COLUMNS = %w[path sha256 source].freeze

        # @return [Regexp] a line git writes when it could not merge
        CONFLICT = /^(<{7}|={7}|>{7}|\|{7})/

        module_function

        # @param file [String]
        # @param labels [Array<String>] what the copy step puts in ~/.agents
        # @return [Array<Row>] sorted; none when there is no file
        # @raise [ConfigError] for a merge conflict, or any line dota does not write
        def read(file, labels:)
          return [] unless File.exist?(file)

          refuse!(file, 1) unless File.file?(file)
          text = File.read(file, encoding: Encoding::UTF_8)
          conflict!(file) if text.b.match?(CONFLICT)
          header, *lines = CSV.parse(text)
          refuse!(file, 1) unless header == COLUMNS
          rows = lines.each_with_index.filter_map { |fields, index| row(fields, labels) || refuse!(file, index + 2) unless fields == COLUMNS }
          rows.uniq.sort_by(&:to_a)
        rescue CSV::MalformedCSVError => e
          refuse!(file, e.line_number)
        end

        # @param rows [Array<Row>]
        # @return [String]
        def generate(rows)
          CSV.generate(encoding: Encoding::UTF_8) { |csv| [COLUMNS, *rows.map(&:to_a)].each { csv << it } }
        end

        # @param fields [Array<String, nil>]
        # @param labels [Array<String>]
        # @return [Row, nil] nil for a line dota does not write
        def row(fields, labels)
          return unless fields.size == COLUMNS.size

          found = Row.new(*fields)
          found if found.valid?(labels)
        end

        # @param file [String]
        # @return [void]
        # @raise [ConfigError]
        def conflict!(file)
          raise ConfigError, "#{file} holds a git merge conflict. Both sides are right: delete only the lines that start with " \
                             "<<<<<<<, |||||||, ======= and >>>>>>>, keep every other, and run this again"
        end

        # @param file [String]
        # @param line [Integer]
        # @return [void]
        # @raise [ConfigError]
        def refuse!(file, line)
          raise ConfigError, "#{file} is not a file manifest dota wrote (line #{line}). Restore it from git, or delete it: " \
                             "the next install writes it again"
        end
        private_class_method :row, :conflict!, :refuse!
      end
    end
  end
end
