# frozen_string_literal: true

require "digest"

module Dot
  module Agent
    class FileManifest
      # One file the profile installs.
      #
      # @!attribute [r] path
      #   @return [String] relative to the home directory, always under `.agents/`: the manifest is shared, so
      #     a machine whose AGENTS_DIR is elsewhere spells it the same
      # @!attribute [r] sha256
      #   @return [String]
      # @!attribute [r] source
      #   @return [String] the configuration's name for it, or `profile` or `dot-agent` for what no source brings
      Row = Data.define(:path, :sha256, :source) do
        # Every file below a source, found the way the copy step reads it:
        # links followed, `.git` left out.
        #
        # @param key [String] `skills/tidy`, its place under ~/.agents
        # @param from [String] the file or folder
        # @param source [String]
        # @return [Array<Row>]
        def self.of(key, from, source)
          return [new(path: ".agents/#{key}", sha256: Digest::SHA256.file(from).hexdigest, source:)] unless File.directory?(from)

          (Dir.children(from) - [".git"]).flat_map { of("#{key}/#{it}", File.join(from, it), source) }
        end

        # @return [Array<String>] its columns, in the order of the file
        def to_a = [path, sha256, source]

        # @return [String] `skills/tidy` for a file in it, `AGENTS.md` as it is
        def item = path.split("/")[1, 2].join("/")

        # @return [String] `skills`, `context`, `AGENTS.md` and so on
        def label = path.split("/")[1].to_s

        # @param labels [Array<String>] what the copy step puts in ~/.agents
        # @return [Boolean] whether dota could have written it
        def valid?(labels)
          return false unless [path, source].all? { plain?(it) } && SafePath.relative?(path) && sha256.to_s.match?(/\A[0-9a-f]{64}\z/)

          root, label, *rest = path.split("/")
          root == ".agents" && labels.include?(label) && (rest.any? || label == Copier::INSTRUCTIONS) && rest.none? { it.casecmp?(".git") }
        end

        private

        # @param text [String, nil]
        # @return [Boolean] whether it is text without control characters
        def plain?(text) = !text.nil? && !text.empty? && text.dup.force_encoding(Encoding::UTF_8).valid_encoding? && !text.match?(/[\x00-\x1f]/)
      end
    end
  end
end
