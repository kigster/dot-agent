# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # The last step of `dota configure`: opens the gem's context templates in
      # the profile's `context/`, one by one, in the person's editor, and
      # commits the files they wrote in. That commit takes those files and
      # nothing else in the profile.
      #
      # The configuration is written by now, so an editor that is missing or
      # fails ends this step with a warning.
      class ContextFiles
        # @return [String] the commit message
        MESSAGE = "Write my agent context"

        # @return [Hash{Symbol => String}] why a file the editor closed is not committed
        SKIPPED = { unchanged: "unchanged", blank: "saved without text of yours" }.freeze

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
        # @param editor [#call] opens a file and waits; given the file and `with:`
        # @param git [ProfileGit]
        def initialize(paths:, reporter:, prompt:, editor:, git: ProfileGit.new(directory: paths.profile))
          @reporter = reporter
          @prompt = prompt
          @editor = editor
          @git = git
          @files = Dir.glob("*.md", base: templates = File.join(paths.profile_template, "context")).sort.map do |name|
            ContextFile.new(template: File.join(templates, name), profile: paths.profile)
          end
        end

        # @param context [Boolean, nil] false skips the step, true opens the files without asking; nil asks
        # @param yes [Boolean] open the files without asking
        # @param with [String, nil] the editor to use
        # @param dry_run [Boolean] name the files, open none
        # @return [void]
        # @raise [ConfigError] when git cannot commit what was written; the files stay as saved
        # @raise [Interrupt] when the person cancels the question
        # @raise [Interrupted] when the editor was interrupted; nothing is committed
        def call(context: nil, yes: false, with: nil, dry_run: false)
          return if context == false
          return reporter.note("nobody at a terminal, so your context files were not opened: #{names}") unless prompt
          return reporter.note("dry run: would open your context files: #{names}") if dry_run
          return unless context || yes || wanted?

          commit(edit(openable, with:))
        end

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [#yes?, nil]
        attr_reader :prompt

        # @return [#call]
        attr_reader :editor

        # @return [ProfileGit]
        attr_reader :git

        # @return [Array<ContextFile>]
        attr_reader :files

        # @return [String]
        def names = files.map(&:path).join(", ")

        # @return [Boolean] the person's answer; yes is the default while a file is still to be written
        # @raise [Interrupt] when the person cancels
        def wanted?
          reporter.note("context files tell every agent about you and how you work: #{names}")
          prompt.yes?("Open them one by one in your editor?", default: files.reject(&:obstacle).any?(&:unwritten?))
        rescue ::TTY::Reader::InputInterrupt, EOFError
          raise Interrupt
        end

        # @return [Array<ContextFile>] the files an editor may open, once it said why not the others
        def openable
          files.select do |file|
            obstacle = file.obstacle
            reporter.warn("not opened: #{obstacle}") if obstacle
            obstacle.nil?
          end
        end

        # @param opened [Array<ContextFile>]
        # @param with [String, nil]
        # @return [Array<ContextFile>] the ones the person wrote in, up to the first the editor failed on
        # @raise [Interrupted]
        def edit(opened, with:)
          opened.each_with_object([]) do |file, written|
            outcome = visit(file, with:)
            next written << file if outcome == :written

            reporter.note("#{file.path}: #{SKIPPED.fetch(outcome)}, so it is not committed")
          rescue Interrupted
            raise
          rescue Error => e
            reporter.warn("#{e.message}; your configuration is written, and you can edit the files in context/ yourself")
            break written
          end
        end

        # @param file [ContextFile]
        # @param with [String, nil]
        # @return [Symbol] the file's {ContextFile#outcome}
        # @raise [Error] when the editor cannot be found, fails or is interrupted
        def visit(file, with:)
          file.prepare
          editor.call(file.file, with:)
          file.outcome
        ensure
          file.tidy
        end

        # @param written [Array<ContextFile>]
        # @return [void]
        # @raise [ConfigError]
        def commit(written)
          return if written.empty?
          return reporter.warn("your profile is not a git repository, so nothing was committed") unless git.repository?

          paths = written.map(&:path).select { git.changes(it).any? }
          return if paths.empty?

          git.commit(message: MESSAGE, only: paths)
          reporter.ok("committed #{paths.join(", ")} as #{MESSAGE.inspect}")
        rescue ConfigError => e
          raise ConfigError, "your configuration and context files are written, but #{e.message}"
        end
      end
    end
  end
end
