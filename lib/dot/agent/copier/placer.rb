# frozen_string_literal: true

require "digest"
require "fileutils"

module Dot
  module Agent
    class Copier
      # Installs one copy-table row into ~/.agents and counts what it did.
      #
      # A folder (skills, plugins, context, bin) goes in item by item, and
      # never as a whole. An installed skill or plugin from a fetched source stays
      # as it is unless the run updates or overwrites. Then, as context, bin and
      # what the profile holds itself always do, an item
      # dot-agent copied and nobody has touched since follows its source; an
      # item it did not write, or one edited after it did, is left alone, or
      # under --overwrite saved aside first.
      # A single file (AGENTS.md) is replaced only when it holds nobody's
      # edits, or under --overwrite, which saves the edits aside first.
      class Placer
        # The outcomes that leave an installed skill or plugin as it is: a copy
        # nobody edited that is behind its source, and anything else.
        #
        # @return [Array<Symbol>]
        SKIPPED = %i[outdated foreign].freeze

        # @param agents [String] the ~/.agents directory
        # @param reporter [Reporter]
        # @param dry_run [Boolean]
        # @param overwrite [Boolean]
        # @param update [Boolean] whether an installed skill or plugin follows its source
        # @param following [Array<String>] the ones that follow it in every run, as `skills/tidy`
        # @param provenance [Provenance] what earlier runs copied
        # @param held [Array<String>] items to keep though the work directory lacks them
        def initialize(agents:, reporter:, dry_run:, overwrite:, update:, following:, provenance:, held: [])
          @held = held
          @following = following
          @provenance = provenance
          @agents = agents
          @reporter = reporter
          @dry_run = dry_run
          @overwrite = overwrite
          @update = update
          @outcomes = {}
        end

        # @return [Hash{String => Symbol}] what became of each skill and plugin, `skills/tidy` => `:new`,
        #   `:same`, `:gone` (its source failed), `:updated`, `:replaced`, `:kept`, or one of {SKIPPED}
        attr_reader :outcomes

        # @param entry [Entry, Bundle, Instructions]
        # @return [Summary] what this one row added to the run
        # @raise [Error] when a file cannot be copied
        def call(entry)
          target = File.join(agents, entry.label)
          return absent(entry) unless entry.present?

          retire(entry, target) + place(entry, target)
        end

        private

        # @return [Provenance]
        attr_reader :provenance

        # @return [Array<String>]
        attr_reader :held

        # @return [String]
        attr_reader :agents

        # @return [Reporter]
        attr_reader :reporter

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Boolean]
        attr_reader :overwrite

        # @return [Boolean]
        attr_reader :update

        # @return [Array<String>]
        attr_reader :following

        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [Summary]
        def place(entry, target)
          # A folder of skills, commands or bundles is a set of independent
          # items, so one that is already installed still takes what it lacks.
          return place_items(entry, target) if items?(entry, target)
          return current(entry) if current?(entry, target) && !overwrite
          return conflict(entry) if File.exist?(target) && !overwrite && !ours?(entry, target)

          replace(entry, target)
        end

        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [Boolean] whether the row goes in item by item, into a real directory already there
        def items?(entry, target) = entry.directory? && File.directory?(target) && !File.symlink?(target)

        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [Boolean] whether a single file is installed and already says what it would be replaced with
        def current?(entry, target)
          !entry.directory? && File.file?(target) && !File.symlink?(target) && File.read(target) == entry.text
        end

        # The composed AGENTS.md changes whenever the profile's half does, and
        # a file still exactly as an earlier run wrote it holds nobody's edits,
        # so it is brought up to date without --overwrite.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [Boolean]
        def ours?(entry, target)
          !entry.directory? && File.file?(target) && !File.symlink?(target) && provenance.unchanged?(entry.label, target)
        end

        # @param entry [Entry, Bundle, Instructions]
        # @return [Summary]
        def current(entry)
          outcomes[entry.label] = :same
          reporter.note("#{entry.label} #{dim("already up to date")}")
          Summary.zero.with(existing: 1)
        end

        # Takes back what an earlier run copied and the work directory no
        # longer has: a source the profile removed, or a skill it filtered out.
        # Only a generated row is reconciled, since only those are rebuilt from
        # the profile on every run. The skills about dota itself need no source: see {OwnSkills}.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [Summary]
        def retire(entry, target)
          return Summary.zero unless entry.generated? && File.directory?(target) && !File.symlink?(target)

          wanted = entry.items.map { File.basename(it) }
          kept, unwanted = provenance.retired(entry.label, wanted).partition { held.include?("#{entry.label}/#{it}") }
          kept.each { gone("#{entry.label}/#{it}") }
          own, retired = unwanted.partition { OwnSkills.include?(entry.label, it) }
          # No source has them, so the manifest names none, and the files stay.
          own.each { outcomes["#{entry.label}/#{it}"] = :retired }
          retired.sum(Summary.zero) { retire_item(entry.label, File.join(target, it)) }
        end

        # @param label [String]
        # @param path [String] one recorded item under ~/.agents/label
        # @return [Summary]
        def retire_item(label, path)
          name = File.basename(path)
          summary = Summary.zero
          if provenance.unchanged?(label, path)
            discard(label, path)
            summary = summary.with(removed: 1)
          elsif File.exist?(path) || File.symlink?(path)
            reporter.warn("#{label}/#{name} is no longer installed but was edited after dot-agent copied it, left alone")
          else
            # Perhaps a run was killed while it erased this: take what is left.
            SafePath.scratch_beside(path) unless dry_run
          end
          provenance.forget(label, name)
          outcomes["#{label}/#{name}"] = :retired
          summary
        end

        # One that dota found there may be the only copy of somebody's work.
        #
        # @param label [String]
        # @param path [String]
        # @return [void]
        def discard(label, path)
          name = "#{label}/#{File.basename(path)}"
          if provenance.adopted?(label, path)
            reporter.warn("#{name}: the profile no longer installs it, and dota did not write this copy, so it is saved as #{set_aside(label, path)}")
          else
            erase(path) unless dry_run
            reporter.ok("#{name} #{dim("removed: the profile no longer installs it")}")
          end
        end

        # Renamed before it is deleted, so that a run killed in the middle
        # leaves nothing that passes for a copy somebody edited.
        #
        # @param path [String]
        # @return [void]
        def erase(path)
          doomed = SafePath.scratch_beside(path)
          File.rename(path, doomed)
          FileUtils.rm_rf(doomed)
        end

        # Missing generated output means the build installs none, which is
        # worth a warning; anything else missing is merely not shipped.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @return [Summary]
        def absent(entry)
          if entry.generated?
            reporter.warn("#{entry.label} #{dim("not built: nothing configured installs one")}")
          else
            reporter.note("#{entry.label} #{dim("nothing to install: neither the gem nor the profile has one")}")
          end
          Summary.zero.with(skipped: 1)
        end

        # Only what changed is named; what is already current is one number.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [Summary]
        def place_items(entry, target)
          found = entry.items.map { |item| place_item(entry, item, File.join(target, File.basename(item))).tap { note(entry, item, it) } }
          existing = found.count { [:same, *SKIPPED].include?(it) }
          report_items(entry.label, found.count(:new), existing + found.count(:kept))
          Summary.zero.with(copied: found.count { %i[new updated replaced].include?(it) }, existing:, conflicts: found.count(:kept))
        end

        # @param entry [Entry, Bundle, Instructions]
        # @param item [String]
        # @param outcome [Symbol]
        # @return [void]
        def note(entry, item, outcome)
          outcomes["#{entry.label}/#{File.basename(item)}"] = outcome
        end

        # @param entry [Entry, Bundle, Instructions]
        # @param item [String] the source
        # @param dest [String] its place under ~/.agents
        # @return [Symbol] as in {#outcomes}
        def place_item(entry, item, dest)
          name = "#{entry.label}/#{File.basename(item)}"
          return gone(name) if gone?(entry, item)
          return copy_new(entry, item, dest, name) unless File.exist?(dest) || File.symlink?(dest)
          return same(entry, dest) if same?(item, dest)

          ours = provenance.unchanged?(entry.label, dest)
          return ours ? :outdated : :foreign unless overwrite || follows?(entry, name)
          return bring_up_to_date(entry, item, dest, name) if ours
          return keep(name) unless overwrite

          replace_item(entry, item, dest, name)
        end

        # A source that failed may leave links in the work directory to skills
        # it no longer has. What they brought to ~/.agents before stays there.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @param item [String]
        # @return [Boolean] whether item is a generated link that leads nowhere
        def gone?(entry, item) = entry.generated? && File.symlink?(item) && !File.exist?(item)

        # @param name [String]
        # @return [Symbol]
        def gone(name)
          reporter.warn("#{name}: its source could not supply it in this run; what was installed before stays")
          :gone
        end

        # @param entry [Entry, Bundle, Instructions]
        # @param name [String] such as `skills/tidy`
        # @return [Boolean] whether this run brings an installed copy up to date with its source
        def follows?(entry, name) = !entry.generated? || update || following.include?(name)

        # @return [Symbol]
        def copy_new(entry, item, dest, name)
          copy_item(entry, item, dest) unless dry_run
          reporter.ok("#{name} #{dim("new")}")
          :new
        end

        # @param item [String]
        # @param dest [String]
        # @return [Boolean] whether dest is a real copy of exactly what item holds
        def same?(item, dest) = !File.symlink?(dest) && SafePath.content_fingerprint(item) == SafePath.content_fingerprint(dest)

        # A copy identical to its source is recorded, so that it follows the
        # source from then on. Unless dota wrote it, it is marked as found
        # there, and saved aside before it is replaced or removed. Only a plain one, though: a `.git` or a link inside is something the copy
        # never writes and the comparison never sees, so the folder is the
        # user's, and an update or retirement would delete it unsaved.
        #
        # @return [Symbol]
        def same(entry, dest)
          provenance.record(entry.label, dest, adopted: true) unless dry_run || provenance.unchanged?(entry.label, dest) || !SafePath.plain_tree?(dest)
          :same
        end

        # @return [Symbol]
        def bring_up_to_date(entry, item, dest, name)
          saved = set_aside(entry.label, dest) if provenance.adopted?(entry.label, dest)
          copy_item(entry, item, dest) unless dry_run
          reporter.ok("#{name} #{dim("updated#{"; dota did not write the old one, so it is saved as #{saved}" if saved}")}")
          :updated
        end

        # @return [Symbol]
        def keep(name)
          reporter.warn("#{name} differs from its source and is not as dot-agent left it; " \
                        "left alone (--overwrite saves it aside and replaces it)")
          :kept
        end

        # @return [Symbol]
        def replace_item(entry, item, dest, name)
          saved = set_aside(entry.label, dest)
          copy_item(entry, item, dest) unless dry_run
          reporter.warn("#{name} replaced; the old one is saved as #{saved}")
          :replaced
        end

        # See {Copier.set_aside}.
        #
        # @param label [String]
        # @param path [String]
        # @return [String] where it went, relative to ~/.agents
        def set_aside(label, path) = Copier.set_aside(agents, label, path, dry_run:)

        # @param label [String]
        # @param fresh [Integer]
        # @param there [Integer]
        # @return [void]
        def report_items(label, fresh, there)
          detail = fresh.zero? ? "nothing new, #{there} already there" : "#{fresh} new, skipped #{there} already there"
          reporter.note("#{label} #{dim(detail)}")
        end

        # @param entry [Entry, Bundle, Instructions]
        # @return [Summary]
        def conflict(entry)
          outcomes[entry.label] = :kept
          reporter.warn("#{entry.label} already there, pass --overwrite to replace it")
          Summary.zero.with(conflicts: 1)
        end

        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [Summary]
        def replace(entry, target)
          report_overrides(entry)
          save_edits(entry, target)
          unless dry_run
            # Whatever stood here that was not dot-agent's is under .backups
            # now. A real folder for a folder row never reaches here: it goes
            # in item by item.
            if entry.directory?
              FileUtils.rm_rf(target)
              copy_items(entry, target)
            else
              write_file(entry, target)
            end
          end
          if entry.directory?
            entry.items.each { note(entry, it, gone?(entry, it) ? :gone : :new) }
          else
            outcomes[entry.label] = :updated
          end
          reporter.ok("#{entry.label} #{dim("<- #{entry.origin}")}")
          Summary.zero.with(copied: 1)
        end

        # A single installed file that differs from the one shipped holds
        # somebody's edits, and --overwrite asks for the shipped text, not for
        # those edits to vanish: they are moved aside under a {BackupName}.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [void]
        def save_edits(entry, target)
          return set_aside_file(entry, target, "a link") if File.symlink?(target)
          return set_aside_file(entry, target, "a folder") if File.directory?(target)
          return unless File.file?(target)
          return set_aside_file(entry, target, "a file") if entry.directory?
          return if File.read(target) == entry.text || provenance.unchanged?(entry.label, target)

          saved = BackupName.free(target)
          FileUtils.mv(target, saved) unless dry_run
          reporter.warn("#{entry.label} held edits, saved as #{File.basename(saved)}")
        end

        # A file where a folder belongs, a folder where a file does, or a link
        # where anything does, is
        # somebody's, and --overwrite asks for the shipped copy, not for what
        # was there to vanish. A link is moved as a link, so what it named
        # stays where it is and the link can be put back.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @param kind [String] what stood there, for the report
        # @return [void]
        def set_aside_file(entry, target, kind)
          reporter.warn("#{entry.label} was #{kind}, saved as #{set_aside(entry.label, target)}")
        end

        # The profile replacing a generic section is what it is for, but a
        # replacement nobody hears about reads as the generic rule vanishing.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @return [void]
        def report_overrides(entry)
          return if entry.directory?

          entry.overrides.each { reporter.warn("#{entry.label}: the profile's \"#{it}\" section replaces the generic one") }
        end

        # Written beside the target and renamed over it, so a write that fails
        # leaves the old file, never a missing or truncated one that every
        # agent reads.
        #
        # @param entry [Instructions]
        # @param target [String]
        # @return [void]
        def write_file(entry, target)
          provenance.intend(entry.label, target, "file:#{Digest::SHA256.hexdigest(entry.text)}")
          SafePath.write_atomically(target, entry.text)
          provenance.record(entry.label, target)
        end

        # @param entry [Entry, Bundle, Instructions]
        # @param target [String]
        # @return [void]
        def copy_items(entry, target)
          FileUtils.mkdir_p(target)
          provenance.clear(entry.label)
          entry.items.each do |item|
            name = File.basename(item)
            gone?(entry, item) ? gone("#{entry.label}/#{name}") : copy_item(entry, item, File.join(target, name))
          end
        end

        # Every item is recorded as it lands, so a later run can tell its own
        # unedited copy, which it keeps current, from anything else.
        #
        # @param entry [Entry, Bundle, Instructions]
        # @param item [String]
        # @param dest [String]
        # @return [void]
        def copy_item(entry, item, dest)
          provenance.intend(entry.label, dest, SafePath.content_fingerprint(item).to_s)
          Tree.copy(item, dest)
          return if provenance.record(entry.label, dest)

          reporter.warn("#{entry.label}/#{File.basename(dest)} holds a name the install record cannot keep; dota will not update or remove it")
        end

        # @param text [String]
        # @return [String]
        def dim(text) = reporter.paint(text, 2)
      end
    end
  end
end
