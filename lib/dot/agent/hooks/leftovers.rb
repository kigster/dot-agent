# frozen_string_literal: true

require "digest"

module Dot
  module Agent
    class Hooks
      # The hooks {Hooks#remove} leaves that run something in one directory,
      # whoever wrote them: they break when that directory is deleted. It
      # reads every file dota puts hooks in, recorded or not, and refuses
      # none, since it only tells a person what to look at.
      class Leftovers
        # @return [Integer] how much of a line is shown
        SHOWN = 160

        # @param directory [String]
        # @param home [String]
        def initialize(directory:, home:)
          @home = home
          names = [directory, (File.realpath(directory) if File.directory?(directory) && !File.symlink?(directory))].compact.uniq
          @inside = /(?<![\w.-])#{Regexp.union(names.map { plain(it) })}(?![\w.-])/
        end

        # @param path [String] a settings file or a plugin
        # @param claim [Claim, nil] what the record says dota added there
        # @return [Array<String>] a line for each hook, with the file it is in
        def call(path, claim)
          text = read(path)
          return [] if text.nil? || (claim&.plugin? && claim.sha256.include?(Digest::SHA256.hexdigest(text)))

          found = File.basename(path) == Claim::PLUGIN ? lines(text) : handlers(text, claim)
          found.map { "#{Sources::Labels.new(work: path, home:).tilde(path)}: #{it}" }
        end

        private

        # @return [String]
        attr_reader :home

        # @return [Regexp] the directory, or something in it, in {#plain} text
        attr_reader :inside

        # @param path [String]
        # @return [String, nil] nil when there is no file, or none that can be read
        def read(path)
          File.read(path, encoding: Encoding::UTF_8).scrub if File.file?(path)
        rescue SystemCallError
          nil
        end

        # @param text [String] JSON
        # @param claim [Claim, nil]
        # @return [Array<String>]
        def handlers(text, claim)
          document = Document.parse(text, "")
          claim&.entries.to_a.each { document.remove(it) if document.include?(it) }
          document.entries.select { inside?(it.handler.values_at("command", "args").flatten.join(" ")) }.map(&:label)
        rescue ConfigError
          lines(text)
        end

        # @param text [String]
        # @return [Array<String>] the lines that name the directory, numbered as an editor does
        def lines(text)
          text.lines.each.with_index(1).select { |line, _| inside?(line) }.map { |line, number| "line #{number}: #{line.strip[0, SHOWN]}" }
        end

        # @param text [String]
        # @return [Boolean]
        def inside?(text) = plain(text).match?(inside)

        # A path the way a shell takes it, however it was written: quoted,
        # escaped for the shell, for JSON or for both, or from the home directory.
        #
        # @param text [String]
        # @return [String]
        def plain(text)
          text.delete("\\\\\"'").gsub(%r{(?:\$HOME|\$\{HOME\}|(?<![\w./-])~)(?=/)}) { home }
        end
      end
    end
  end
end
