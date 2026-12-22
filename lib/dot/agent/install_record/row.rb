# frozen_string_literal: true

require "digest"

module Dot
  module Agent
    class InstallRecord
      # One installed file or link.
      #
      # @!attribute [r] path
      #   @return [String] relative to the home directory; absolute when it is outside it
      # @!attribute [r] kind
      #   @return [String] `file` or `link`
      # @!attribute [r] sha256
      #   @return [String, nil] a file's digest
      # @!attribute [r] target
      #   @return [String, nil] what a link holds, as written
      Row = Data.define(:path, :kind, :sha256, :target) do
        # @param path [String] a file or a link on disk
        # @param name [String] how the record spells that path
        # @return [Row] what is there now
        def self.read(path, name:)
          return new(path: name, kind: "link", target: utf8(File.readlink(path))) if File.symlink?(path)

          new(path: name, kind: "file", sha256: (Digest::SHA256.file(path).hexdigest if File.file?(path)))
        end

        # File names come tagged with the locale's encoding, and two strings
        # of the same bytes but different encodings are not equal.
        #
        # @param text [String]
        # @return [String] the same bytes, as UTF-8
        def self.utf8(text) = text.dup.force_encoding(Encoding::UTF_8)

        # @param path [String]
        # @param kind [String]
        # @param sha256 [String, nil]
        # @param target [String, nil]
        def initialize(path:, kind:, sha256: nil, target: nil) = super

        # @return [Boolean]
        def link? = kind == "link"

        # @return [Boolean] whether the row could be one dota wrote: a path with no way out of the
        #   folder it is under, and exactly the column its kind needs
        def valid?
          return false unless plain?(path) && SafePath.relative?(path.delete_prefix("/"))

          case kind
          when "file" then target.nil? && sha256.to_s.match?(/\A[0-9a-f]{64}\z/)
          when "link" then sha256.nil? && plain?(target)
          else false
          end
        end

        private

        # @param text [String, nil]
        # @return [Boolean] whether it is text without control characters
        def plain?(text) = !text.nil? && !text.empty? && text.valid_encoding? && !text.match?(/[\x00-\x1f]/)
      end
    end
  end
end
