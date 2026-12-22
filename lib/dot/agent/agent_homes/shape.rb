# frozen_string_literal: true

module Dot
  module Agent
    class AgentHomes
      # What makes a file or folder a skill or a plugin. Anything else in a
      # {Place} is left alone: it may be the agent's, or nothing dota knows.
      module Shape
        # @return [Symbol] a folder with a SKILL.md, or with a plugin manifest: Claude Code loads plugins from skills/ too
        SKILL = :skill
        # @return [Symbol] a folder with a plugin manifest
        MANIFEST = :manifest
        # @return [Symbol] a folder with a plugin manifest or a plugin's parts
        BUNDLE = :bundle
        # @return [Symbol] a TypeScript or JavaScript module, for one agent only
        SCRIPT = :script

        # @return [String] the file that makes a folder a skill
        SKILL_FILE = "SKILL.md"
        # @return [Array<String>] the files that make a folder a plugin
        MANIFESTS = %w[.claude-plugin/plugin.json .codex-plugin/plugin.json .grok-plugin/plugin.json plugin.json].freeze
        # @return [Array<String>] what a plugin without a manifest holds
        PARTS = %w[skills commands agents hooks/hooks.json .mcp.json .lsp.json].freeze
        # @return [Array<String>] what makes a folder a script plugin
        MODULES = %w[index.ts index.js package.json].freeze

        module_function

        # @param shape [Symbol]
        # @param path [String] followed when it is a link
        # @return [Boolean] whether it is one whole skill or plugin
        def match?(shape, path)
          case shape
          when SKILL then skill?(path) || manifest?(path)
          when MANIFEST then manifest?(path)
          when BUNDLE then manifest?(path) || PARTS.any? { File.exist?(File.join(path, it)) }
          when SCRIPT then script?(path)
          end
        end

        # What {.match?} goes by, the most telling last: a folder is still
        # recognised for as long as the last of these is in it.
        #
        # @param shape [Symbol]
        # @return [Array<String>] relative to the folder
        def marks(shape)
          { SKILL => [*MANIFESTS, SKILL_FILE], MANIFEST => MANIFESTS, BUNDLE => [*PARTS, *MANIFESTS], SCRIPT => MODULES }.fetch(shape)
        end

        # @param path [String]
        # @return [Boolean]
        def skill?(path) = File.file?(File.join(path, SKILL_FILE))

        # @param path [String]
        # @return [Boolean]
        def manifest?(path) = MANIFESTS.any? { File.file?(File.join(path, it)) }

        # @param path [String]
        # @return [Boolean]
        def script?(path)
          return MODULES.any? { File.file?(File.join(path, it)) } if File.directory?(path)

          File.file?(path) && path.match?(/(?<!\.d)\.[cm]?[jt]s\z/)
        end
      end
    end
  end
end
