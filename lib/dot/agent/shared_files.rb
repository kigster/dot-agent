# frozen_string_literal: true

module Dot
  module Agent
    # The files `dota` itself writes into the profile, for every machine that
    # shares it. A person need not know when they change, so `dota local pull`
    # does not stop for them: it keeps what both sides added.
    #
    # This is the one list of them. A new file is a line in {TABLES}.
    module SharedFiles
      # @return [Hash{String => Array<String>}] each CSV => its header
      TABLES = {
        FileManifest::PATH => FileManifest::Table::COLUMNS,
        Sources::Commits::PATH => Sources::Commits::Table::COLUMNS
      }.freeze

      # @return [String] where git is told to merge the tables by keeping the lines of both sides
      ATTRIBUTES = ".gitattributes"

      # @return [Hash{String => Rows, Rules}] each file => how to read and merge it
      KINDS = { **TABLES.transform_values { Rows.new(it) }, ATTRIBUTES => Rules.new(TABLES.keys.map { "#{it} merge=union" }) }.freeze

      module_function

      # @param path [String] relative to the profile
      # @return [Boolean]
      def include?(path) = KINDS.key?(path)

      # Whether only dota changed a file. What a person wrote in it is theirs.
      #
      # @param path [String] relative to the profile
      # @param before [String, nil] what it held; nil when it was not there
      # @param after [String, nil] what it holds
      # @return [Boolean]
      def ours?(path, before, after) = [before, after].compact.all?(&:valid_encoding?) && KINDS.fetch(path).ours?(before, after)

      # @param path [String] relative to the profile
      # @return [Boolean] whether it is what a killed run left while it wrote one of these files
      def leftover?(path)
        name = File.basename(path)[/\A\.(.+)\.dot-agent-\d+\z/, 1]
        !name.nil? && KINDS.key?(File.join(File.dirname(path), name).delete_prefix("./"))
      end

      # Deletes what killed runs left beside these files, which git would take
      # for new ones and a commit of everything would record. dota writes them
      # as plain files, so a folder or a link of that name is not its own.
      #
      # @param profile [String] the profile directory
      # @return [void]
      def sweep(profile)
        KINDS.keys.map { File.dirname(it) }.uniq.each do |folder|
          directory = File.join(File.realpath(profile), folder)
          SafePath.sweep(directory) { leftover?(File.join(folder, it)) && File.lstat(File.join(directory, it)).file? }
        end
      end

      # Keeps what either side added since base, and drops what either took
      # out. A side without the file has no say.
      #
      # @param path [String]
      # @param base [String, nil]
      # @param here [String, nil]
      # @param there [String, nil]
      # @return [String, nil]
      def merge(path, base:, here:, there:)
        return here || there unless here && there

        KINDS.fetch(path).merge(base.to_s, here, there)
      end
    end
  end
end
