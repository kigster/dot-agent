# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # Where `explain --output` puts the document: a file, or STDOUT for `-`.
      # A file gets all of the document or is not touched.
      class Destination
        # @return [String] the FILE that stands for STDOUT
        STDOUT_NAME = "-"

        # @param file [String] as the user typed it
        # @param out [MaskedStream] STDOUT
        # @param reporter [Reporter] told which file was written
        # @param overwrite [Boolean] whether a file that exists may be replaced
        # @raise [UsageError] when file is no name: blank, or the next flag
        def initialize(file, out:, reporter:, overwrite: false)
          raise UsageError, "-o needs a FILE, not #{file.inspect}; - is STDOUT" unless name?(file)

          @file = file
          @out = out
          @reporter = reporter
          @overwrite = overwrite
        end

        # @return [Boolean]
        def stdout? = file == STDOUT_NAME

        # Refuses what {#write} could not do, before the document is converted.
        #
        # @param binary [Boolean] whether the document is no text
        # @return [void]
        # @raise [UsageError] for a binary document on a terminal
        # @raise [Error] when the file may not be written
        def check!(binary:)
          return check_file! unless stdout?
          raise UsageError, "a PDF is not for a terminal; write it to a file with -o FILE, or redirect STDOUT" if binary && out.tty?
        end

        # @param content [String] the whole document
        # @return [void]
        # @raise [Error] when it cannot be written
        def write(content)
          return out.write_verbatim(content) if stdout?

          check_file!
          SafePath.write_atomically(target, content, mode: (File.stat(target).mode & 0o777 if File.exist?(target)))
          reporter.ok("wrote #{file}")
        rescue SystemCallError => e
          raise Error, "cannot write #{file}: #{SystemCallError.new(nil, e.errno).message}"
        end

        private

        # @return [String]
        attr_reader :file

        # @return [MaskedStream]
        attr_reader :out

        # @return [Reporter]
        attr_reader :reporter

        # @return [Boolean]
        attr_reader :overwrite

        # The option takes whatever follows it, so `-o --pdf` would write a file named `--pdf`.
        #
        # @param file [String]
        # @return [Boolean]
        def name?(file) = file == STDOUT_NAME || !(file.strip.empty? || file.start_with?("-"))

        # @return [String] the file itself, where a link leads to one
        def target = File.realdirpath(file)

        # @return [void]
        # @raise [Error]
        def check_file!
          directory = File.dirname(file)
          raise Error, "#{file} is a directory; name a file in it" if file.end_with?("/") || File.directory?(file)
          raise Error, "there is no directory #{directory}; create it first" unless File.directory?(directory)
          raise Error, "#{file} is not a regular file; use -o - for STDOUT" if File.exist?(file) && !File.file?(file)
          raise Error, "#{file} exists; pass --overwrite to replace it" if !overwrite && (File.exist?(file) || File.symlink?(file))
        end
      end
    end
  end
end
