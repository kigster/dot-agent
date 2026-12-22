# frozen_string_literal: true

require "csv"

module Dot
  module Agent
    class Sources
      class Commits
        # Reads and writes the CSV. After git's `union` merge a source may have
        # the rows of two machines and the header may come twice: that is no damage.
        module Table
          # @return [Array<String>] the header
          COLUMNS = %w[source repo commit recorded_at].freeze

          # @return [Regexp] a line git writes when it could not merge
          CONFLICT = /^(<{7}|={7}|>{7}|\|{7})/

          module_function

          # @param file [String]
          # @return [Array<Row>] none when there is no file
          # @raise [ConfigError] for a merge conflict, or any line dota does not write
          def read(file)
            return [] unless File.exist?(file)

            refuse!(file, 1) unless File.file?(file)
            text = File.read(file, encoding: Encoding::UTF_8)
            conflict!(file) if text.b.match?(CONFLICT)
            header, *lines = CSV.parse(text)
            refuse!(file, 1) unless header == COLUMNS
            lines.each_with_index.filter_map { |fields, index| row(fields) || refuse!(file, index + 2) unless fields == COLUMNS }
          rescue CSV::MalformedCSVError => e
            refuse!(file, e.line_number)
          end

          # @param rows [Array<Row>]
          # @return [String]
          def generate(rows)
            CSV.generate(encoding: Encoding::UTF_8) { |csv| [COLUMNS, *rows.sort_by(&:to_a).map(&:to_a)].each { csv << it } }
          end

          # @param fields [Array<String, nil>]
          # @return [Row, nil] nil for a line dota does not write
          def row(fields)
            found = Row.new(*fields) if fields.size == COLUMNS.size
            found if found&.valid?
          end

          # @param file [String]
          # @return [void]
          # @raise [ConfigError]
          def conflict!(file)
            raise ConfigError, "#{file} holds a git merge conflict. Delete only the lines that start with <<<<<<<, |||||||, ======= and " \
                               ">>>>>>>, keep every other, and run this again: of two commits for one source, dota takes the one recorded last"
          end

          # @param file [String]
          # @param line [Integer]
          # @return [void]
          # @raise [ConfigError]
          def refuse!(file, line)
            raise ConfigError, "#{file} is not a list of commits dota wrote (line #{line}). Restore it from git, or delete it: " \
                               "the next install then records the commits this machine has"
          end
          private_class_method :row, :conflict!, :refuse!
        end
      end
    end
  end
end
