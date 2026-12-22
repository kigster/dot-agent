# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # What to know before gathered files are committed: which look like they
      # hold a secret, and which git will leave out.
      class Warnings
        # @return [Integer] how many lines a list has; the rest are counted
        SHOWN = 20

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param git [ProfileGit]
        # @param label [Sources::Labels]
        def initialize(paths:, reporter:, git:, label:)
          @profile = paths.profile
          @reporter = reporter
          @git = git
          @label = label
          @secrets = Secrets.new(rules_file: paths.secret_rules)
        end

        # Names each suspicious file and line, never what is on it.
        #
        # @param files [Array<String>] absolute
        # @return [Boolean] whether there is any
        def secrets?(files)
          found = files.flat_map { |file| secrets.scan(file).map { [file, it] } }
          list(found) { |file, finding| "#{shown(file)}#{":#{finding.line}" if finding.line} looks like it holds #{finding.what}" }
          found.any?
        end

        # What the profile's .gitignore keeps out never reaches another machine.
        # A folder that is ignored as a whole is one line.
        #
        # @return [void]
        def ignored
          return unless git.repository?

          out = git.read("--no-optional-locks", "ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory", "--", Vault::FOLDER)
          list(out.split("\0").sort_by { it.end_with?("/") ? 0 : 1 }) { "git ignores #{Sources::Labels.printable(it)}, so other machines will not get it" }
        rescue ConfigError
          nil # the offer to commit says what is wrong with the repository
        end

        # @param paths [Array<String>] files and folders, absolute
        # @return [Array<String>] every file in them, links followed as the copy follows them
        def files(paths)
          paths.flat_map do |path|
            File.directory?(path) ? files((Dir.children(path) - [".git"]).sort.map { File.join(path, it) }) : [path]
          end
        end

        private

        # @return [String]
        attr_reader :profile

        # @return [Reporter]
        attr_reader :reporter

        # @return [ProfileGit]
        attr_reader :git

        # @return [Sources::Labels]
        attr_reader :label

        # @return [Secrets]
        attr_reader :secrets

        # @param file [String]
        # @return [String] from the profile's folder when it is in there
        def shown(file) = file.start_with?("#{profile}/") ? Sources::Labels.printable(file.delete_prefix("#{profile}/")) : label.tilde(file)

        # @param things [Array]
        # @yield each of the first {SHOWN}
        # @yieldreturn [String] its line
        # @return [void]
        def list(things)
          things.first(SHOWN).each { reporter.warn(yield(*it)) }
          reporter.warn("... and #{things.size - SHOWN} more") if things.size > SHOWN
        end
      end
    end
  end
end
