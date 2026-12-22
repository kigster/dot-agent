# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Purge
      # Deletes what was listed and confirmed. Each item is compared with the
      # list again right before it goes, since the question may have waited for hours.
      class Eraser
        # What makes a folder a skill or a plugin goes last, so the rest of a
        # folder whose deletion was interrupted is found by the next purge.
        #
        # @return [Array<String>]
        LAST = [AgentHomes::Shape::SKILL_FILE, *AgentHomes::Shape::MANIFESTS.map { it.split("/").first }, *AgentHomes::Shape::MODULES].freeze

        # @param record [InstallRecord] as it is now
        # @param reporter [Reporter]
        # @param label [Sources::Labels]
        def initialize(record:, reporter:, label:)
          @record = record
          @reporter = reporter
          @label = label
        end

        # @param plans [Array<Plan>]
        # @return [Array<String>] what is still there
        def call(plans) = plans.flat_map { |plan| erase(plan) + uninstall(plan) }

        private

        # @return [InstallRecord]
        attr_reader :record

        # @return [Reporter]
        attr_reader :reporter

        # @return [Sources::Labels]
        attr_reader :label

        # @param plan [Plan]
        # @return [Array<String>]
        def erase(plan)
          failed = plan.entries.reject { erased?(it) }.map { label.tilde(it.path) }
          done = plan.entries.size - failed.size
          reporter.ok("#{plan.name}: removed #{done} of #{plan.entries.size} skills, plugins and links") if plan.entries.any?
          failed
        end

        # @param entry [Entry]
        # @return [Boolean]
        def erased?(entry)
          return true unless File.exist?(entry.path) || File.symlink?(entry.path)

          still?(entry) ? delete(entry.path) : report(entry, "it changed since it was listed")
          !File.exist?(entry.path) && !File.symlink?(entry.path)
        rescue SystemCallError => e
          report(entry, e.message)
          false
        end

        # @param entry [Entry]
        # @return [Boolean] whether it is what was listed, in the place it was, and still not dota's
        def still?(entry) = entry.item.place.link_on_the_way.nil? && !record.installed?(entry.path) && entry.same_as?(entry.path)

        # @param entry [Entry]
        # @param reason [String]
        # @return [void]
        def report(entry, reason) = reporter.bad("#{label.tilde(entry.path)} is still there: #{reason}")

        # @param path [String]
        # @return [void]
        # @raise [SystemCallError]
        def delete(path)
          return File.delete(path) if File.symlink?(path) || !File.directory?(path)

          Dir.children(path).partition { !LAST.include?(it) }.flatten.each { FileUtils.remove_entry(File.join(path, it)) }
          Dir.rmdir(path)
        end

        # What the agent says afterwards counts, not each command's status: one
        # command may take several plugins that came together.
        #
        # @param plan [Plan]
        # @return [Array<String>]
        def uninstall(plan)
          return [] if plan.plugins.empty?

          problems = plan.plugins.to_h { [it.id, plan.marketplace.remove(it)] }
          now = plan.marketplace.list
          left = now.known? ? problems.keys & now.plugins.map(&:id) : problems.compact.keys
          left.each { reporter.bad("#{plan.name}: #{it} is still installed#{": #{problems[it]}" if problems[it]}") }
          reporter.ok("#{plan.name}: uninstalled #{problems.size - left.size} of #{problems.size} marketplace plugins")
          left
        end
      end
    end
  end
end
