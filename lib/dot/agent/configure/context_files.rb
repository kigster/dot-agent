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
        SKIPPED = { unchanged: "unchanged", blank: "saved without text of yours", gone: "deleted or renamed" }.freeze

        # @return [Integer] the seconds within which nobody opens, reads and closes a file: an editor
        #   that ends sooner and changed nothing did not wait for the person
        AT_ONCE = 1

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
        # @param editor [#call] opens a file and waits; given the file and `with:`
        # @param git [ProfileGit]
        # @param clock [#call] the time in seconds, from any fixed point
        def initialize(paths:, reporter:, prompt:, editor:, git: ProfileGit.new(directory: paths.profile),
                       clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
          @reporter = reporter
          @prompt = prompt
          @editor = editor
          @git = git
          @clock = clock
          # The profile's own directory may be a link, to a checkout elsewhere; nothing below it may.
          profile = File.symlink?(paths.profile) ? File.realpath(paths.profile) : paths.profile
          @files = Dir.glob("*.md", base: templates = File.join(paths.profile_template, "context")).sort.map do |name|
            ContextFile.new(template: File.join(templates, name), profile:)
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

        # @return [#call]
        attr_reader :clock

        # @return [Array<ContextFile>]
        attr_reader :files

        # @return [String]
        def names = files.map(&:path).join(", ")

        # @return [Boolean] the person's answer; yes is the default while a file is still to be written
        #   and no when the input ends
        # @raise [Interrupt] when the person cancels
        def wanted?
          reporter.note("context files tell every agent about you and how you work: #{names}")
          prompt.yes?("Open them one by one in your editor?", default: files.reject(&:obstacle).any?(&:unwritten?))
        rescue ::TTY::Reader::InputInterrupt
          raise Interrupt
        rescue EOFError
          reporter.warn("the input ended before you answered, so no context file was opened")
          false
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
          left = []
          opened.each_with_object([]) do |file, written|
            outcome = visit(file, with:)
            next written << file if outcome == :written
            next left << file if outcome == :left

            reporter.note("#{file.path}: #{SKIPPED.fetch(outcome)}, so it is not committed")
          rescue Interrupted
            raise
          rescue Error => e
            reporter.warn("#{e.message}; your configuration is written, and you can edit the files in context/ yourself")
            break written
          end
        ensure
          explain(left) if left.any?
        end

        # @param left [Array<ContextFile>] the files an editor that did not wait may still be opening
        # @return [void]
        def explain(left)
          paths = left.map(&:path)
          reporter.warn("your editor returned at once, so dota cannot tell when you are done with #{paths.join(", ")}. " \
                        "They stay where they are, and what you save in them is not committed")
          if git.repository?
            reporter.note("once you have written them, commit them with: #{git.command(:commit, message: MESSAGE, only: paths)}")
            reporter.note("leave out of that command any file you did not write in, or it commits the template")
          end
          reporter.note("to have dota do it, set $VISUAL or $EDITOR with the flag that makes your editor wait, or pass --with")
        end

        # @param file [ContextFile]
        # @param with [String, nil]
        # @return [Symbol] the file's {ContextFile#outcome}; :left when the editor did not wait
        # @raise [Error] when the editor cannot be found, fails or is interrupted
        def visit(file, with:)
          file.prepare
          started = clock.call
          editor.call(file.file, with:)
          outcome = file.outcome
          outcome = :left if outcome == :unchanged && clock.call - started < AT_ONCE
          outcome
        ensure
          file.tidy unless outcome == :left
        end

        # @param written [Array<ContextFile>]
        # @return [void]
        # @raise [ConfigError]
        def commit(written)
          return if written.empty?
          return reporter.warn("your profile is not a git repository, so nothing was committed") unless git.repository?

          paths, same = written.map(&:path).partition { git.changes(it).any? }
          same.each { reporter.note("#{it}: #{git.ignored?(it) ? "git ignores it, so it is not committed" : "the same as in your last commit"}") }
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
