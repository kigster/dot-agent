# frozen_string_literal: true

require "json"
require "yaml"

module Dot
  module Agent
    class Gather
      # What a skill or plugin says about itself, in the frontmatter of its
      # SKILL.md or in its manifest, and when it was last changed. Somebody else
      # wrote these files, so nothing in them is trusted to have any shape.
      #
      # @!attribute [r] version
      #   @return [Gem::Version, nil]
      # @!attribute [r] description
      #   @return [String, nil]
      # @!attribute [r] author
      #   @return [String, nil] the name it gives for its author
      # @!attribute [r] repository
      #   @return [String, nil] the address of the repository it says it is from
      # @!attribute [r] main
      #   @return [String] the text of SKILL.md, or of the manifest
      # @!attribute [r] main_time
      #   @return [Time] when that file was last changed
      # @!attribute [r] newest_time
      #   @return [Time] when any file in it was last changed
      Metadata = Data.define(:version, :description, :author, :repository, :main, :main_time, :newest_time) do
        class << self
          # @param directory [String] a skill or a plugin
          # @return [Metadata]
          def read(directory)
            file = main_file(directory)
            text = file ? File.read(file, encoding: Encoding::UTF_8).scrub : ""
            said = [front(text), manifest(directory)].compact
            nested = said.map { it["metadata"] }.grep(Hash)
            new(version: version(said + nested), description: text_of(said, "description"), author: author(said + nested),
                repository: repository(said + nested), main: text, main_time: File.mtime(file || directory), newest_time: newest(directory))
          end

          private

          # @param directory [String]
          # @return [String, nil] its SKILL.md, its manifest, or the folder's first file; nil when it holds none
          def main_file(directory)
            names = [AgentHomes::Shape::SKILL_FILE, *AgentHomes::Shape::MANIFESTS]
            names.map { File.join(directory, it) }.find { File.file?(it) } || files(directory).min
          end

          # @param text [String]
          # @return [Hash, nil] the YAML between the first two `---` lines
          def front(text)
            yaml = text[/\A---[ \t]*\r?\n(.*?)^---[ \t]*\r?$/m, 1]
            found = yaml && YAML.safe_load(yaml, permitted_classes: [Date, Time])
            as_written(found, YAML.parse(yaml).root) if found.is_a?(Hash)
          rescue Psych::Exception, ArgumentError
            nil
          end

          # To YAML `version: 1.10` is the number 1.1, so a version is taken as
          # the text that is there.
          #
          # @param found [Hash]
          # @param mapping [Psych::Nodes::Mapping] what it was read from
          # @return [Hash]
          def as_written(found, mapping)
            mapping.children.each_slice(2).with_object(found.dup) do |(key, value), said|
              next unless key.is_a?(Psych::Nodes::Scalar)

              said["version"] = value.value if key.value == "version" && value.is_a?(Psych::Nodes::Scalar)
              said["metadata"] = as_written(said["metadata"], value) if key.value == "metadata" && said["metadata"].is_a?(Hash)
            end
          end

          # @param directory [String]
          # @return [Hash, nil]
          def manifest(directory)
            file = AgentHomes::Shape::MANIFESTS.map { File.join(directory, it) }.find { File.file?(it) }
            found = file && JSON.parse(File.read(file, encoding: Encoding::UTF_8).scrub)
            found if found.is_a?(Hash)
          rescue JSON::ParserError
            nil
          end

          # @param said [Array<Hash>]
          # @param key [String]
          # @return [String, nil] the first text under that key
          def text_of(said, key) = said.map { it[key] }.grep(String).map(&:strip).find { !it.empty? }

          # @param said [Array<Hash>]
          # @return [Gem::Version, nil]
          def version(said)
            # A number in a manifest has lost its last zero by now, so it says nothing certain.
            text = said.map { it["version"] }.grep_v(Float).compact.first.to_s.strip.delete_prefix("v")
            Gem::Version.new(text) if !text.empty? && Gem::Version.correct?(text)
          end

          # @param said [Array<Hash>]
          # @return [String, nil]
          def author(said) = text_of(said, "author") || text_of(said.map { it["author"] }.grep(Hash), "name")

          # @param said [Array<Hash>]
          # @return [String, nil]
          def repository(said) = text_of(said, "repository") || text_of(said.map { it["repository"] }.grep(Hash), "url")

          # @param directory [String]
          # @return [Time]
          def newest(directory) = files(directory).map { File.mtime(it) }.max || File.mtime(directory)

          # @param directory [String]
          # @return [Array<String>] every file in it, `.git` left out
          def files(directory)
            (Dir.children(directory) - [".git"]).map { File.join(directory, it) }.flat_map { File.directory?(it) ? files(it) : [it] }
          end
        end
      end
    end
  end
end
