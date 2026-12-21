# frozen_string_literal: true

require "date"
require "fileutils"
require "yaml"

module Dot
  module Agent
    module Configure
      # Writes the profile's `config/configuration.yml`, with the schema copy
      # beside it that editors read. A configuration already there is moved
      # aside first, under its {BackupName}.
      class Writer
        # @return [String] the line that points editors at the schema
        HEADER = "# yaml-language-server: $schema=./configuration.schema.json\n"

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param today [Date] the date in a backup's name
        def initialize(paths:, reporter:, today: Date.today)
          @paths = paths
          @reporter = reporter
          @today = today
        end

        # @param configuration [Hash] already validated
        # @return [void]
        def call(configuration)
          file = paths.config_file
          FileUtils.mkdir_p(File.dirname(file))
          back_up(file) if File.exist?(file)
          FileUtils.cp(paths.config_schema, File.dirname(file))
          File.write(file, "#{HEADER}#{YAML.dump(configuration)}")
          reporter.ok("wrote #{Sources::Labels.new(work: paths.work, home: paths.home).tilde(file)}")
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Date]
        attr_reader :today

        # @param file [String]
        # @return [void]
        def back_up(file)
          backup = BackupName.free(file, today:)
          FileUtils.mv(file, backup)
          reporter.note("saved the configuration that was there as #{File.basename(backup)}")
        end
      end
    end
  end
end
