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

        module_function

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
