# frozen_string_literal: true

require "socket"

module Dot
  module Agent
    # Everything `dota` installed on this machine: a row for each file the copy
    # step wrote, or found already as it would have written it, with its SHA-256, and for each link the link step made, with
    # its target. It is the only thing that says what may be replaced or
    # deleted, so whatever has no row is somebody else's.
    #
    # It lives beside what it describes, in ~/.agents, and never leaves the
    # machine. It decides what is deleted, so it is not trusted: a malformed
    # file is refused whole, and so is one naming a file outside the folders
    # `dota` copies into. A link in a place this run makes none (see {Places})
    # is kept in the file but never acted on.
    #
    # @example May this path be touched?
    #   record = Dot::Agent::InstallRecord.load(paths)
    #   record.installed?("/home/alan/.claude/skills/tidy") #=> true: dota's, edited or not
    #   record.unchanged?("/home/alan/.agents/skills/tidy") #=> true: still exactly as installed
    class InstallRecord
      # @return [String] its name inside ~/.agents
      FILE = ".dot-agent-installed.csv"

      # @param paths [Paths]
      # @return [InstallRecord] the record on disk, or an empty one
      # @raise [ConfigError] when the file is a link, or not a record dota wrote
      def self.load(paths)
        places = Places.new(paths)
        file = SafePath.reject_link!(File.join(File.expand_path(paths.agents), FILE))
        new(file:, places:, rows: Table.read(file, places))
      end

      # @param file [String] where {#save} writes
      # @param places [Places]
      # @param rows [Array<Row>]
      def initialize(file:, places:, rows: [])
        @file = file
        @places = places
        @table = rows.to_h { [it.path, it] }
      end

      # @return [String] the CSV in ~/.agents
      attr_reader :file

      # @return [Array<Row>] every row, sorted by path
      def rows = table.values.sort_by(&:path)

      # Did `dota` install this path? The question to ask before touching a
      # skill or a plugin: true for a link it made that still has the target it
      # gave it, for a file it wrote, and for a folder that holds something it
      # installed, whether or not somebody edited it since. A path reached
      # through the link of a whole folder counts as the copy it leads to.
      # False for a path that is not there, and for a link somebody made to an
      # installed copy.
      #
      # @param path [String] absolute
      # @return [Boolean]
      def installed?(path)
        places.names_of(path).any? { |name| within(name).any? { placed?(it) } }
      end

      # Did `dota` put this here itself? Like {#installed?}, but false for what
      # it only found and recorded, see {#adopted?}: that is somebody's own.
      #
      # @param path [String] absolute
      # @return [Boolean]
      def wrote?(path)
        places.names_of(path).any? { |name| within(name).any? { placed?(it) && !it.adopted? } }
      end

      # Did `dota` make this very link? Unlike {#installed?} it is false for a
      # link of somebody's own to a folder `dota` put something into, which is
      # what a ~/.claude kept with the dotfiles is.
      #
      # @param path [String] absolute
      # @return [Boolean] whether a row for exactly this path is a link, and it still has the target it was given
      def own_link?(path)
        row = table[places.name(path)]
        !row.nil? && row.link? && status(row) == :unchanged
      end

      # Whether a file, link or folder is exactly what was installed: the same
      # files with the same content, nothing added and nothing missing. Only
      # then may it be replaced or removed. An empty folder is not seen.
      #
      # @param path [String] absolute
      # @return [Boolean] never true for a path with no row
      def unchanged?(path)
        expected = within(places.name(path))
        expected.any? && contents(expected) == snapshot(path)&.then { contents(it) }
      end

      # Whether something recorded there was not written by dota, but found with
      # the content dota would have written. It may be the only copy of
      # somebody's work, so it is moved aside where dota would delete its own.
      #
      # @param path [String] absolute
      # @return [Boolean]
      def adopted?(path) = within(places.name(path)).any?(&:adopted?)

      # @param row [Row] one of {#rows}
      # @return [Symbol] `:unchanged`, `:changed`, `:gone`, `:through_link` when a folder on the way to
      #   it is a symbolic link, or `:elsewhere` for a link in a place this run makes none
      def status(row)
        path = path_of(row)
        return :elsewhere unless places.owns?(row)
        return :gone unless File.exist?(path) || File.symlink?(path)
        return :through_link if places.through_link?(path)

        Row.read(path, name: row.path) == row.content ? :unchanged : :changed
      end

      # @param row [Row]
      # @return [String] its absolute path
      def path_of(row) = places.absolute(row.path)

      # Records what is at path now, in place of what was recorded there.
      #
      # @param path [String] a file, a link, or a folder of real files
      # @param adopted [Boolean] whether it was there, and dota did not write it
      # @return [Array<Row>, nil] its rows; nil, with no row left, for a folder holding a link or a
      #   `.git`, a name the record cannot hold, or a place dota does not install into
      def add(path, adopted: false)
        forget(path)
        written_by = adopted ? "unknown" : "dota"
        found = snapshot(path)&.map { it.link? ? it : it.with(written_by:) }
        return unless found&.all? { it.valid? && places.owns?(it) }

        found.each { table[it.path] = it }
      end

      # @param path [String]
      # @return [void]
      def forget(path) = below(places.name(path)).each { table.delete(it.path) }

      # Drops the row of a link that is no longer there, and nothing below it.
      #
      # @param path [String]
      # @return [void]
      def forget_link(path)
        name = places.name(path)
        table.delete(name) if table[name]&.link?
      end

      # @param folder [String] absolute
      # @return [Array<String>] the names of the items recorded directly under it, sorted
      def names_under(folder)
        prefix = "#{places.name(folder)}/"
        rows.select { it.path.start_with?(prefix) && places.owns?(it) }.map { it.path.delete_prefix(prefix).split("/").first }.uniq
      end

      # @return [void]
      def save
        return if rows.empty? && !File.exist?(file)

        Table.write(file, rows)
      end

      # @return [void]
      def delete
        File.delete(file) if File.file?(file) && !places.through_link?(file)
      end

      private

      # @return [Places]
      attr_reader :places

      # @return [Hash{String => Row}] by path
      attr_reader :table

      # @param name [String] a path as a row spells it
      # @return [Array<Row>] the row for it, and those of everything below it
      def below(name) = table.values.select { it.path == name || it.path.start_with?("#{name}/") }

      # @param name [String]
      # @return [Array<Row>] {#below}, without the rows that must not be acted on
      def within(name) = below(name).select { places.owns?(it) }

      # @param row [Row]
      # @return [Boolean] whether what stands there is still what dota put there, edits aside
      def placed?(row)
        path = path_of(row)
        row.link? ? File.symlink?(path) && File.readlink(path) == row.target : File.file?(path) && !File.symlink?(path)
      end

      # @param rows [Array<Row>]
      # @return [Array<Row>] what they say is there, sorted by path
      def contents(rows) = rows.map(&:content).sort_by(&:path)

      # @param path [String]
      # @return [Array<Row>, nil] a row for the link or file, or for every file of the folder;
      #   nil when nothing is there, or the folder holds something the copy never writes
      def snapshot(path)
        return [Row.read(path, name: places.name(path))] if File.symlink?(path) || File.file?(path)
        return unless SafePath.plain_tree?(path)

        Dir.children(path).flat_map { snapshot(File.join(path, it)) }
      end
    end
  end
end
