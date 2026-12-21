# frozen_string_literal: true

require "date"
require "fileutils"
require "yaml"

module Dot
  module Agent
    module Configure
      # Writes the profile's `config/configuration.yml`, with the schema copy
      # beside it that editors read. A configuration already there that
      # differs is copied aside first, under its {BackupName}; one that is
      # already the same is left alone. The new file is written beside the
      # old one and renamed over it, so a failed write never leaves the
      # profile without a configuration.
      class Writer
        # @return [String] the line that points editors at the schema
        HEADER = "# yaml-language-server: $schema=./configuration.schema.json\n"

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param extras [#call, nil] names what the configuration there holds that the new one cannot
        # @param today [Date] the date in a backup's name
        def initialize(paths:, reporter:, extras: nil, today: Date.today)
          @paths = paths
          @reporter = reporter
          @extras = extras
          @today = today
        end

        # @param configuration [Hash] already validated
        # @return [void]
        def call(configuration)
          text = "#{HEADER}#{YAML.dump(configuration)}"
          FileUtils.mkdir_p(File.dirname(file))
          FileUtils.cp(paths.config_schema, File.dirname(file))
          return reporter.ok("#{label} already holds this configuration") if File.file?(file) && File.read(file) == text

          back_up if File.exist?(file)
          replace(text)
          reporter.ok("wrote #{label}")
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [#call, nil]
        attr_reader :extras

        # @return [Date]
        attr_reader :today

        # @return [String]
        def file = paths.config_file

        # @param path [String]
        # @return [String] path, with the home directory as ~
        def label(path = file) = Sources::Labels.new(work: paths.work, home: paths.home).tilde(path)

        # @return [void]
        def back_up
          backup = BackupName.free(file, today:)
          FileUtils.cp(file, backup, preserve: true)
          lost = extras ? extras.call(existing) : []
          if lost.any?
            reporter.warn("the configuration there has sections the shipped one does not: #{lost.join(", ")}; " \
                          "the new configuration leaves them out, and they stay only in #{label(backup)}")
          end
          reporter.note("saved the configuration that was there as #{File.basename(backup)}")
        end

        # @return [Object] the configuration there now, parsed; nil when it does not parse
        def existing
          YAML.safe_load_file(file)
        rescue Psych::Exception
          nil
        end

        # @param text [String]
        # @return [void]
        def replace(text)
          temporary = File.join(File.dirname(file), ".#{File.basename(file)}.#{Process.pid}.tmp")
          File.write(temporary, text)
          File.rename(temporary, file)
        ensure
          FileUtils.rm_f(temporary) if temporary
        end
      end
    end
  end
end
