# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # The editors `--with` accepts, as one table.
      module Editors
        # @return [Array<Editor>] every editor, in the order help lists them
        ALL = [
          Editor.new(name: "vscode", binaries: %w[code], flags: %w[--wait],
                     install_hint: "In VS Code, run \"Shell Command: Install 'code' command in PATH\" " \
                                   "from the Command Palette"),
          Editor.new(name: "cursor", binaries: %w[cursor], flags: %w[--wait],
                     install_hint: "In Cursor, run \"Shell Command: Install 'cursor' command\" " \
                                   "from the Command Palette"),
          Editor.new(name: "vim", binaries: %w[vim], flags: [], install_hint: nil),
          Editor.new(name: "emacs", binaries: %w[emacs], flags: [], install_hint: nil),
          Editor.new(name: "jetbrains", binaries: %w[rubymine idea webstorm pycharm], flags: %w[--wait],
                     install_hint: "In the IDE, choose Tools > Create Command-line Launcher")
        ].freeze

        # Programs that open their own window and return at once, each with
        # the flag that makes it wait and every form in which that flag may
        # already be there: some, Zed among them, refuse it twice. A short flag
        # counts inside a cluster, as in `-nw`.
        #
        # - `code` and `cursor`: https://code.visualstudio.com/docs/configure/command-line;
        #   the other VS Code builds and forks are taken to share it
        # - `zed`: https://zed.dev/docs/reference/cli
        # - `subl`: https://www.sublimetext.com/docs/command_line.html
        # - `mate`: https://github.com/textmate/textmate/blob/master/Applications/mate/src/mate.mm
        # - JetBrains, which has no `-w`:
        #   https://www.jetbrains.com/help/idea/working-with-the-ide-features-from-command-line.html
        # - `bbedit`: `--wait`, from its user forum; whether it has a `-w` is not confirmed
        # - Vim, whose `-fn`, `-fg` and `-font` are other flags: https://vimhelp.org/starting.txt.html
        #
        # @return [Hash{Array<String> => Array(String, Regexp)}]
        WAITING = {
          %w[code code-insiders codium cursor windsurf zed subl mate] => ["--wait", /\A(?:--wait|-[a-zA-Z]*w[a-zA-Z]*)\z/],
          %w[rubymine idea webstorm pycharm bbedit] => ["--wait", /\A--wait\z/],
          %w[gvim mvim] => ["-f", /\A(?:--nofork|-[a-zA-Z]*f)\z/]
        }.freeze

        # @return [String] says on purpose that the editor is not to wait
        NO_WAIT = "--no-wait"

        module_function

        # The flag `$VISUAL` or `$EDITOR` leaves out: dota acts on what was
        # saved once the editor ends, so an editor that returns at once has to
        # be told to wait.
        #
        # @param words [Array<String>] the program as typed, and its arguments
        # @return [Array<String>] the flag to put after the program; empty when it waits, is told not to, or is not known
        def waiting(words)
          flag, present = WAITING.find { |programs, _| programs.include?(File.basename(words.first)) }&.last
          return [] if flag.nil? || words.drop(1).any? { it == NO_WAIT || present.match?(it) }

          [flag]
        end

        # @return [Array<String>] the valid `--with` values
        def names = ALL.map(&:name)

        # @param name [String] a `--with` value
        # @return [Editor]
        # @raise [UsageError] when no editor has that name
        def fetch(name)
          ALL.find { it.name == name.to_s } ||
            raise(UsageError, "unknown editor #{name.to_s.inspect} for --with; choose one of #{names.join(", ")}")
        end
      end
    end
  end
end
