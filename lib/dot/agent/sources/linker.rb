# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Sources
      # One run's claims on skills/ and plugins/: what it installed, under
      # which owner, and from where. Every link and every bundle copy is
      # claimed here before anything is written, so a dry run previews the
      # same prune a real one would perform.
      class Linker
        # @param manifest [Manifest] the record this run writes
        # @param reporter [Reporter]
        # @param labels [Labels]
        # @param dry_run [Boolean]
        # @param local [Array<String>] owners whose content lives in the profile, which win a clash
        def initialize(manifest:, reporter:, labels:, dry_run:, local: [])
          @manifest = manifest
          @reporter = reporter
          @labels = labels
          @dry_run = dry_run
          @local = local
          @installed = {}
          @claimed = {}
          @refused = []
        end

        # @return [Manifest]
        attr_reader :manifest

        # Links `source` at `dest` for `owner`, unless something else is in
        # the way.
        #
        # @param source [String] absolute path to link to
        # @param dest [String] absolute path of the link
        # @param owner [String] manifest key that may claim this path
        # @return [String, nil] dest when it is (or under a dry run would be) linked
        def link(source, dest, owner:)
          return refuse(dest) unless claimable?(dest) || leads_to?(dest, source)
          return nil if clash?(source, dest, owner)

          claimed[dest] = { owner:, source: }
          installed[dest] = owner
          write_link(source, dest, owner) unless dry_run
          dest
        end

        # Claims a bundle copy, which the block makes, so that it is written
        # only once the claim holds and recorded only once it is written.
        #
        # @param source [String] the bundle to copy
        # @param dest [String]
        # @param owner [String]
        # @yield writes the copy; not called under a dry run, or when it is there already
        # @return [String, nil] the destination when the claim held, nil when it did not
        def claim(source, dest, owner:)
          return refuse(dest) unless claimable?(dest) || copy_of?(dest, source)
          return taken(dest, owner) if installed?(dest)

          installed[dest] = owner
          return dest if dry_run

          wanted = SafePath.content_fingerprint(source)
          unless SafePath.fingerprint(dest) == wanted
            manifest.intend(dest, owner, wanted)
            yield
          end
          manifest.record(dest, owner)
          dest
        end

        # @param dest [String]
        # @return [Boolean] whether this run installed it
        def installed?(dest) = installed.key?(dest)

        # Whether the configuration still asks for what is at dest, although
        # this run may have had to leave it alone.
        #
        # @param dest [String]
        # @return [Boolean]
        def wanted?(dest) = installed?(dest) || refused?(dest)

        # @param dest [String]
        # @return [Boolean] whether this run left alone what stands there
        def refused?(dest) = refused.include?(dest)

        # Whether this run left alone a copy it once made for owner, because
        # somebody edited it since. It is still that owner's bundle.
        #
        # @param dest [String]
        # @param owner [String]
        # @return [Boolean]
        def edited?(dest, owner) = refused?(dest) && manifest.owner(dest) == owner

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [Labels]
        attr_reader :labels

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Array<String>]
        attr_reader :local

        # @return [Hash{String => String}] dest => owner, this run
        attr_reader :installed

        # @return [Array<String>] what this run would have installed, had something else not been there
        attr_reader :refused

        # The same dest, and what it was pointed at, so that two things trying
        # to install under one name can be told apart from one thing installed
        # twice.
        #
        # @return [Hash{String => Hash}]
        attr_reader :claimed

        # Refuse to let an install step land on something it does not own. A
        # path is this installer's to replace only when the manifest says it
        # put it there and it is still exactly what it put there; a skill
        # folder somebody made, or a copy somebody edited, is theirs.
        #
        # @param dest [String]
        # @return [Boolean]
        def claimable?(dest)
          SafePath.reject_link!(File.dirname(dest))
          (!File.exist?(dest) && !File.symlink?(dest)) || manifest.unchanged?(dest)
        end

        # Whether dest is already the link this run would make. A record can
        # lose such a link (a run killed before it wrote one, a linked home
        # before paths were resolved), and making it again changes nothing.
        #
        # @param dest [String]
        # @param source [String]
        # @return [Boolean]
        def leads_to?(dest, source) = File.symlink?(dest) && File.readlink(dest) == source

        # The same for a bundle: exactly the copy this run would make, or the
        # one an earlier version made, with its links as they were. That one
        # also took a whole repository's `.git`, which changes with every pull,
        # so it is not compared; a `.git` the source has not got is somebody's.
        #
        # @param dest [String]
        # @param source [String]
        # @return [Boolean]
        def copy_of?(dest, source)
          return false if File.symlink?(dest) || !File.directory?(dest)
          return false if File.exist?(File.join(dest, ".git")) && !File.exist?(File.join(source, ".git"))

          [SafePath.fingerprint(source, skip: [".git"]), SafePath.content_fingerprint(source)].include?(SafePath.fingerprint(dest, skip: [".git"]))
        end

        # @param dest [String]
        # @return [nil]
        def refuse(dest)
          refused << dest
          why = manifest.owner(dest) ? "was changed after dota installed it" : "was not put there by dota"
          reporter.warn("#{File.basename(dest)} already exists and #{why}; left alone. " \
                        "To install dota's, move #{dest} aside and run it again")
          nil
        end

        # Two different things installing under one name is not something to
        # pick a winner for. Left alone, the second overwrites the first and
        # the run reports both as installed. Name the clash and keep the first.
        #
        # This is what a repository filing its skills as `<thing>/skills/SKILL.md`
        # rather than `<thing>/skills/<name>/SKILL.md` does to a fan-out: every
        # one of them wants to be called `skills`.
        #
        # @param source [String]
        # @param dest [String]
        # @param owner [String]
        # @return [Boolean] whether it clashed, and was reported
        def clash?(source, dest, owner)
          prior = claimed[dest]
          return false if prior.nil? || prior[:source] == source

          if local.include?(prior[:owner]) && prior[:owner] != owner
            precedence(dest, prior[:owner], owner)
          else
            who = prior[:owner] == owner ? owner : "#{owner} and #{prior[:owner]}"
            reporter.bad("#{File.basename(dest)}: #{who} would install both #{labels.short(prior[:source])} and #{labels.short(source)} here — kept the first")
          end
          true
        end

        # A private resource and a bundled or remote one under the same name is
        # the profile overriding the default, which it may do, out loud.
        #
        # @param dest [String]
        # @param winner [String] the profile-local owner
        # @param loser [String]
        # @return [void]
        def precedence(dest, winner, loser)
          reporter.warn("#{File.basename(dest)}: the profile's #{winner} takes precedence over #{loser}")
        end

        # @param dest [String] a bundle this run already copied
        # @param owner [String] the source that wanted it too
        # @return [nil]
        def taken(dest, owner)
          first = installed[dest]
          if local.include?(first)
            precedence(dest, first, owner)
          else
            reporter.bad("#{labels.short(dest)}: #{first} installed it first this run, kept that copy")
          end
          nil
        end

        # @param source [String]
        # @param dest [String]
        # @param owner [String]
        # @return [void]
        def write_link(source, dest, owner)
          already_right = File.symlink?(dest) && File.readlink(dest) == source
          unless already_right
            # Only ever something {#claimable?} admitted: a link or a copy
            # this installer made and nobody has touched since.
            # The new link is renamed over the old one, so there is always one.
            FileUtils.rm_rf(dest) if File.exist?(dest) && !File.symlink?(dest)
            FileUtils.mkdir_p(File.dirname(dest))
            scratch = SafePath.scratch_beside(dest)
            File.symlink(source, scratch)
            File.rename(scratch, dest)
          end
          manifest.record(dest, owner)
        end
      end
    end
  end
end
