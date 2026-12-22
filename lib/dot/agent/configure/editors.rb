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

        # @return [Hash{Array<String> => Array<String>}] programs that open their own window and return
        #   at once => the flags that make them wait, the one to add first
        WAITING = {
          %w[code code-insiders codium cursor windsurf zed subl mate bbedit rubymine idea webstorm pycharm] => %w[--wait -w],
          %w[gvim mvim] => %w[-f --nofork]
        }.freeze

        module_function

        # The flag `$VISUAL` or `$EDITOR` leaves out: dota acts on what was
        # saved once the editor ends, so an editor that returns at once has to
        # be told to wait.
        #
        # @param words [Array<String>] the program as typed, and its arguments
        # @return [Array<String>] the flag to put after the program; empty when it waits, or is not known
        def waiting(words)
          flags = WAITING.find { |programs, _| programs.include?(File.basename(words.first)) }&.last || []
          words.intersect?(flags) ? [] : flags.first(1)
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
