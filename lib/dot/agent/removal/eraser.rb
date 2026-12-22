# frozen_string_literal: true

module Dot
  module Agent
    class Removal
      # Deletes the installed links and files, one by one, moves aside what dota
      # recorded but did not write, then deletes the folders of
      # ~/.agents that leaves empty. Each is compared with its row again right
      # before it is deleted, so an edit made since the list was shown stays,
      # and nothing goes that the list did not show.
      class Eraser
        # @param plan [Plan]
        # @param paths [Paths]
        # @param reporter [Reporter]
        def initialize(plan:, paths:, reporter:)
          @plan = plan
          @agents = File.expand_path(paths.agents)
          @labels = Copier.labels(paths)
          @reporter = reporter
        end

        # The record is written only once the files and their folders are gone:
        # a run stopped before that finds every row again, and with them the
        # folders it still has to remove.
        #
        # @return [void]
        # @raise [Error] at the first thing that cannot be deleted
        def call
          links, files = plan.removable.partition(&:link?).map { |rows| rows.select { erased?(it) } }
          moved = plan.found.select { |item, rows| moved?(item, rows) }.values.flatten
          folders.each { clear(it) }
          close_record(plan.gone + links + files + moved)
          clear(agents)
          reporter.ok("removed #{files.size} files and #{links.size} links")
          links.flat_map { BackupName.taken(record.path_of(it)) }.each { reporter.note("#{it} is a file of yours that a link took the place of") }
          reporter.note("#{agents} still holds files that were kept, or that dota did not install") if File.directory?(agents)
        rescue SystemCallError => e
          raise Error, "could not remove everything: #{e.message}. The profile is still there; fix that and run it again"
        end

        private

        # @return [Plan]
        attr_reader :plan

        # @return [String] the ~/.agents directory
        attr_reader :agents

        # @return [Array<String>] what the copy step puts in ~/.agents
        attr_reader :labels

        # @return [Reporter]
        attr_reader :reporter

        # @return [InstallRecord]
        def record = plan.record

        # Deletes one file or link, unless it is no longer what the list showed.
        #
        # @param row [InstallRecord::Row]
        # @return [Boolean] whether it was deleted
        def erased?(row)
          status = record.status(row)
          return File.delete(record.path_of(row)).positive? if status == :unchanged && !row.adopted?

          plan.report(row, status) unless status == :gone
          false
        end

        # Moves one item dota did not write to the backups, unless it is no
        # longer what the list showed.
        #
        # @param item [String]
        # @param rows [Array<InstallRecord::Row>]
        # @return [Boolean]
        def moved?(item, rows)
          statuses = rows.to_h { [it, plan.status(it)] }
          unless statuses.values.all?(:found)
            statuses.each { |row, status| plan.report(row, status == :found ? :mixed : status) unless status == :gone }
            return false
          end

          saved = Copier.set_aside(agents, File.basename(File.dirname(item)), item)
          reporter.warn("#{File.basename(item)}: dota did not write this copy, so it is saved as #{File.join(agents, saved)}")
          true
        end

        # What is left in the record is what was kept.
        #
        # @param rows [Array<InstallRecord::Row>] what is not there any more
        # @return [void]
        def close_record(rows)
          rows.each { record.forget(record.path_of(it)) }
          record.rows.empty? ? record.delete : record.save
        end

        # The folders dota made, which are those a recorded file was in: also
        # one already gone, which an interrupted run may have deleted. The copy
        # step also makes its own top folders, such as plugins/, and may put
        # nothing in them. An empty folder somebody added is none of these.
        #
        # @return [Array<String>] deepest first, ~/.agents itself left out
        def folders
          files = (plan.removable + plan.gone + plan.found.values.flatten).reject(&:link?)
          return [] if files.empty?

          found = (files.flat_map { parents(record.path_of(it)) } + labels.map { File.join(agents, it) }).uniq - [agents]
          found.reject { linked?(it) }.sort_by { -it.length }
        end

        # @param path [String]
        # @return [Array<String>] every folder from the one path is in up to ~/.agents
        def parents(path)
          Enumerator.produce(File.dirname(path)) { File.dirname(it) }.take_while { it == agents || it.start_with?("#{agents}/") }
        end

        # @param folder [String]
        # @return [Boolean] whether it is, or is reached through, a symbolic link
        def linked?(folder) = [folder, *parents(folder)].any? { File.symlink?(it) }

        # Removes a folder that holds nothing but what a killed run left.
        #
        # @param folder [String]
        # @return [void]
        def clear(folder)
          SafePath.sweep(folder)
          Dir.rmdir(folder) if !File.symlink?(folder) && File.directory?(folder) && Dir.empty?(folder)
        end
      end
    end
  end
end
