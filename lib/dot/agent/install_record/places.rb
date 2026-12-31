# frozen_string_literal: true

module Dot
  module Agent
    class InstallRecord
      # Where `dota` installs on this machine, and how the record spells those
      # paths. This, and not the record, says which paths may be acted on: files
      # under the folders of ~/.agents the copy step fills, and links into
      # ~/.agents where the link step makes them.
      class Places
        # @param paths [Paths]
        def initialize(paths)
          @home = File.expand_path(paths.home)
          @agents = File.expand_path(paths.agents)
          @claude = File.expand_path(paths.claude)
          @roots = [paths.agents, paths.claude, paths.codex, paths.config_home, paths.grok, paths.pi_agent].map { File.expand_path(it) }
          @labels = Copier.labels(paths)
          @own_skills = OwnSkills.links(paths)
          @instructions = Linker.instruction_links(paths).map { File.expand_path(it) }
        end

        # @param path [String] absolute
        # @return [String] relative to the home directory when it is inside it, else absolute
        def name(path) = Row.utf8(File.expand_path(path).delete_prefix("#{home}/"))

        # @param name [String] a row's path
        # @return [String]
        def absolute(name) = name.start_with?("/") ? name : File.join(home, name)

        # The names a path goes by: its own, and, when the folder it is in
        # leads into ~/.agents or the home directory through links, the one
        # it has there. The path itself is not followed.
        #
        # @param path [String]
        # @return [Array<String>]
        def names_of(path)
          full = File.expand_path(path)
          return [] unless File.exist?(full) || File.symlink?(full)

          real = File.join(File.realpath(File.dirname(full)), File.basename(full))
          aliases = [agents, home].select { File.directory?(it) }.filter_map do |root|
            base = File.realpath(root)
            File.join(root, real.delete_prefix("#{base}/")) if real.start_with?("#{base}/")
          end
          [full, *aliases].map { name(it) }.uniq
        end

        # @param row [Row]
        # @return [Boolean] whether dota could have installed it here
        def owns?(row)
          path = absolute(row.path)
          return false unless name(path) == row.path

          row.link? ? linked?(path, row.target) : copied?(path)
        end

        # Whether a folder on the way to path is a symbolic link: below the home
        # directory, or, for a path outside it, from the folder dota was pointed at down.
        #
        # @param path [String] absolute
        # @return [Boolean]
        def through_link?(path)
          return folders_between(home, path).any? { File.symlink?(it) } if path.start_with?("#{home}/")

          root = roots.find { path.start_with?("#{it}/") }
          root.nil? || [root, *folders_between(root, path)].any? { File.symlink?(it) }
        end

        private

        # @return [String]
        attr_reader :home

        # @return [String]
        attr_reader :agents

        # @return [String]
        attr_reader :claude

        # @return [Array<String>] the folders dota was pointed at, wherever they are
        attr_reader :roots

        # @return [Array<String>] what the copy step puts in ~/.agents
        attr_reader :labels

        # @return [Array<String>] the instruction links
        attr_reader :instructions

        # @return [Array<String>] the links of the skills about dota itself
        attr_reader :own_skills

        # @param path [String]
        # @return [Boolean] a file in one of the copied folders, or AGENTS.md itself; nothing of git's
        def copied?(path)
          return false unless path.start_with?("#{agents}/")

          label, *rest = path.delete_prefix("#{agents}/").split("/")
          labels.include?(label) && (rest.any? || label == Copier::INSTRUCTIONS) && rest.none? { it.casecmp?(".git") }
        end

        # @param path [String]
        # @param target [String]
        # @return [Boolean] an instruction link, one of {OwnSkills}, or the link of a folder or of one item in it, that leads into ~/.agents
        def linked?(path, target)
          return false unless File.expand_path(target, File.dirname(path)).start_with?("#{agents}/")

          instructions.include?(path) || own_skills.include?(path) || File.dirname(path) == claude ||
            Linker::DESCEND_DIRS.any? { File.dirname(path) == File.join(claude, it) }
        end

        # @param root [String]
        # @param path [String]
        # @return [Array<String>] every folder below root on the way to path
        def folders_between(root, path)
          names = File.dirname(path).delete_prefix(root).split("/").reject(&:empty?)
          names.each_index.map { File.join(root, *names[0..it]) }
        end
      end
    end
  end
end
