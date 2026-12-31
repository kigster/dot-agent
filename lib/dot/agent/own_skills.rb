# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    # The skills about `dota` itself: `dot-agent`, which teaches an agent to use
    # `dota` and the review labels, and one for each slash command, such as
    # `/dota-install`. Every `install` puts them into ~/.agents/skills and links
    # them into the skills folder of each coding agent on this machine, whatever
    # the profile lists and the flags select, because an agent that does not know
    # `dota` edits installed copies by hand.
    #
    # They follow the gem: an unedited copy is brought up to date. An edited one
    # is left alone, or under overwrite saved to ~/.agents/.backups first. A
    # skill of the same name that a source of the profile brings wins: it is not
    # touched.
    #
    # @example
    #   skills = Dot::Agent::OwnSkills.new(paths:, reporter:)
    #   skills.copy
    #   skills.link
    #   skills.finish!
    class OwnSkills
      # @return [Array<String>] their folders in resources/skills, and the names agents know them by
      NAMES = %w[dot-agent dota-concept dota-generate dota-install dota-list dota-refresh dota-sdlc github-complete].freeze

      # @return [String] what `list` calls the gem as the owner of these skills
      OWNER = "dota itself"

      # @return [String] the folder of ~/.agents they go into
      LABEL = "skills"

      # @param paths [Paths]
      # @return [Hash{String => String}] the first folder each agent reads skills from, by the agent's own folder
      def self.folders(paths) = places(paths).to_h { [it.root, it.directory] }

      # @param paths [Paths]
      # @return [Array<AgentHomes::Place>] the same folders, as places
      def self.places(paths) = AgentHomes.new(paths).agents.map { |home| home.places.find { it.kind == :skills } }

      # @param paths [Paths]
      # @return [Array<String>] every link an agent may get
      def self.links(paths) = folders(paths).values.product(NAMES).map { File.join(*it) }

      # @param label [String] a folder of ~/.agents
      # @param name [String] an item in it
      # @return [Boolean] whether it is one of these skills
      def self.include?(label, name) = label == LABEL && NAMES.include?(name)

      # @param paths [Paths]
      # @return [Array<String>] the names of those in ~/.agents/skills that dota put there
      # @raise [ConfigError] when the install record is not one dota wrote
      def self.installed(paths)
        record = InstallRecord.load(paths)
        NAMES.select { record.installed?(File.join(paths.agents, LABEL, it)) }
      end

      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param dry_run [Boolean] say what would happen, write nothing
      # @param overwrite [Boolean] replace an edited copy, and repoint links that aim elsewhere
      # @param owners [Hash{String => String}] what the profile's sources bring, `skills/tidy` => the source, see {Sources::Assembly}
      def initialize(paths:, reporter:, dry_run: false, overwrite: false, owners: {})
        @paths = paths
        @reporter = reporter
        @dry_run = dry_run
        @overwrite = overwrite
        @owners = owners
        @failed = []
      end

      # @return [void]
      # @raise [ConfigError] when the install record is not one dota wrote
      # @raise [Error] when a file cannot be copied
      def copy
        return reporter.warn("#{linked} is a symlink, so the skills about dota are not put there") if linked

        record = Copier.installed(paths)
        NAMES.each { place(it, record) }
      ensure
        # What was copied before an error is recorded all the same.
        record.save if record && !dry_run
      end

      # Links the skills that are there into every agent that is here. An agent
      # whose folder is ~/.agents/skills itself has them already. One whose
      # folder cannot be written does not keep the others from theirs, see {#finish!}.
      #
      # @return [void]
      # @raise [ConfigError] when the install record is not one dota wrote
      def link
        return if linked

        names = NAMES.select { !rival(it) && (dry_run || File.directory?(File.join(folder, it))) }
        here = self.class.places(paths).select { File.directory?(it.root) }.reject { shared?(it.directory) }
        elsewhere, own = here.partition(&:link_on_the_way)
        elsewhere.map(&:link_on_the_way).uniq.each { left_out(it) }
        own.each { link_into(it.directory, names) }
      end

      # @return [void]
      # @raise [Error] naming every agent's folder {#link} could not write to
      def finish!
        raise Error, "the skills about dota could not be linked into #{failed.join(", ")}. See the ✗ lines above" if failed.any?
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [Boolean]
      attr_reader :dry_run

      # @return [Boolean]
      attr_reader :overwrite

      # @return [Hash{String => String}]
      attr_reader :owners

      # @return [Array<String>] the agents' folders that could not be written
      attr_reader :failed

      # @param name [String]
      # @return [String, nil] the source of the profile that brings a skill of this name
      def rival(name) = owners["#{LABEL}/#{name}"]

      # Somebody keeps what a link leads to, often in a repository, so nothing is written through one.
      #
      # @return [String, nil] ~/.agents or its skills folder, when that is a symlink
      def linked = [paths.agents, folder].find { File.symlink?(it) }

      # @param dest [String] an agent's skills folder
      # @param names [Array<String>]
      # @return [void]
      def link_into(dest, names)
        Linker.new(paths:, reporter:, dry_run:, overwrite:).link_items(names.to_h { [File.join(dest, it), File.join(folder, it)] })
      rescue SystemCallError => e
        reporter.bad("#{dest}: #{e.message}")
        failed << dest
      end

      # @return [String] ~/.agents/skills
      def folder = File.join(paths.agents, LABEL)

      # @param name [String]
      # @param record [InstallRecord]
      # @return [void]
      def place(name, record)
        return reporter.note("#{LABEL}/#{name} is left to #{rival(name)}, a source in your profile that has one of that name") if rival(name)

        source = File.join(paths.skills_source, name)
        target = File.join(folder, name)
        return found(name, target, record) if current?(source, target)

        outcome = outcome(target, record)
        return reporter.warn("#{LABEL}/#{name} was edited, left alone (--overwrite saves it aside and replaces it)") unless outcome

        write(source, target, record) unless dry_run
        reporter.ok("#{LABEL}/#{name} #{outcome}")
      end

      # @param source [String]
      # @param target [String]
      # @return [Boolean] whether target is a real copy of exactly what the gem ships
      def current?(source, target)
        !File.symlink?(target) && SafePath.content_fingerprint(source) == SafePath.content_fingerprint(target)
      end

      # Clears the way for the shipped copy, where that is allowed. When nothing
      # is known of what the sources brought, as after the work directory was
      # cleared, the old copy may be one of theirs, so it is saved.
      #
      # @param target [String]
      # @param record [InstallRecord]
      # @return [String, nil] what the report says of the copy to be made; nil when none may be
      def outcome(target, record)
        return "new" unless File.exist?(target) || File.symlink?(target)
        return "updated" if record.unchanged?(target) && !record.adopted?(target) && owners.any?

        "replaced; the old one is saved as #{Copier.set_aside(paths.agents, LABEL, target, dry_run:)}" if overwrite || record.unchanged?(target)
      end

      # A copy nobody recorded is recorded as found, as the copy step does it,
      # so that `local remove` moves it aside rather than deletes it.
      #
      # @param name [String]
      # @param target [String]
      # @param record [InstallRecord]
      # @return [void]
      def found(name, target, record)
        reporter.note("#{LABEL}/#{name} already up to date")
        record.add(target, adopted: true) unless dry_run || record.unchanged?(target) || !SafePath.plain_tree?(target)
      end

      # @param source [String]
      # @param target [String]
      # @param record [InstallRecord]
      # @return [void]
      def write(source, target, record)
        FileUtils.mkdir_p(folder)
        Copier.copy(source, target)
        record.add(target)
      end

      # @param dest [String] an agent's skills folder
      # @return [Boolean] whether it is ~/.agents/skills, reached through a link
      def shared?(dest)
        File.directory?(dest) && File.directory?(folder) && File.realpath(dest) == File.realpath(folder)
      end

      # A folder kept somewhere else, such as with the dotfiles, is somebody's
      # repository, and a link in it could not be told from one of theirs.
      #
      # @param link [String] on the way to an agent's skills folder
      # @return [void]
      def left_out(link)
        reporter.warn("#{link} is a symlink to #{File.readlink(link)}, so the skills about dota are not linked there")
      end
    end
  end
end
