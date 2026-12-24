# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    # The profile as a git repository: what is not committed, what `origin`
    # does not have, and the ways to change that (commit, push, and a pull in two steps).
    # `dota local commit`, `push` and `pull` use it, and so does {ProfileSync}
    # after an install. git runs as the user, as an argument list, never
    # through a shell, and only once git itself says that the profile is the
    # repository it would use: every method that runs git raises otherwise. A
    # failure becomes a {ConfigError} that names the command to run by hand,
    # with credentials masked.
    #
    # @example
    #   git = Dot::Agent::ProfileGit.new(directory: paths.profile)
    #   git.commit if git.changed?
    #   git.push if git.origin? && git.unpushed?
    class ProfileGit
      # @return [String] the commit message when none is given
      MESSAGE = "Update my dot-agent profile"

      # @return [Array<String>] the arguments of a `git merge` that only fast-forwards, and replaces no ignored file
      FAST_FORWARD = %w[--ff-only --no-overwrite-ignore FETCH_HEAD].freeze

      # @return [Hash{String => String}] the ref git keeps while something is unfinished => what it is
      UNFINISHED = { "MERGE_HEAD" => "merge", "CHERRY_PICK_HEAD" => "cherry-pick" }.freeze

      # @return [Array<String>] the option that takes `[` and `*` in a path for what they are
      LITERAL = %w[--literal-pathspecs].freeze

      # @return [String] how `git ls-files --stage` starts the line of a link to another repository
      GITLINK = "160000 "

      # @param directory [String] the profile
      # @param runner [Sources::Runner] runs git
      def initialize(directory:, runner: Sources::Runner.new)
        @directory = directory
        @runner = runner
      end

      # Whether the profile looks like a repository. It proves nothing about
      # which repository git would use; {#git} checks that before it runs.
      #
      # @return [Boolean]
      def repository? = File.exist?(File.join(directory, ".git"))

      # `--porcelain` keeps the user's configuration (`status.branch`, colours,
      # relative paths) out of the lines.
      #
      # @param paths [Array<String>] only these, relative to the profile; all when empty
      # @return [Array<String>] one `XY path` line per path a commit would take
      # @raise [ConfigError] when git cannot tell
      def changes(*paths)
        out, = expect!(git("--no-optional-locks", *LITERAL, "status", "--porcelain", "--untracked-files=all", "--", *paths), "read the status of")
        out.lines(chomp: true)
      end

      # @param paths [Array<String>] only these, relative to the profile; all when empty
      # @return [Array<String>] the files, relative to the profile, whose content a commit would take; a deleted one has none
      # @raise [ConfigError] when git cannot tell
      def changed_files(*paths)
        out, = expect!(git("--no-optional-locks", *LITERAL, "status", "--porcelain", "-z", "--no-renames", "--untracked-files=all", "--", *paths), "read the status of")
        out.split("\0").map { it[3..] }.select { File.file?(File.join(directory, it)) }
      end

      # @return [Boolean] whether the working tree differs from the last commit
      # @raise [ConfigError] when git cannot tell
      def changed? = changes.any?

      # @param path [String] relative to the profile
      # @return [Boolean] whether `.gitignore` keeps it out of git
      def ignored?(path) = git("check-ignore", "--quiet", "--", path).last.success?

      # @return [String] the address of `origin` as it was given, before git's `insteadOf` rules change it; not for printing
      # @raise [ConfigError] when git cannot tell
      def origin_address = read("config", "--get", "remote.origin.url").strip

      # @return [Boolean] whether `origin` is set
      def origin? = here.remote?("origin") { git("remote", "get-url", "origin").last.success? }

      # Where a push goes, as git's whole configuration has it, `insteadOf`
      # and `pushurl` included.
      #
      # @return [String] the addresses of `origin`, credentials masked
      def destination
        out, = git("remote", "get-url", "--push", "--all", "origin")
        out.lines(chomp: true).map { Checkout.redact(it) }.join(" and ")
      end

      # @return [Boolean] whether HEAD holds commits its upstream does not, as of the last push
      #   or pull; true when there is no upstream yet, false when there is no commit
      def unpushed?
        return false unless head

        theirs = upstream
        theirs.nil? || here.count("HEAD", without: theirs) { read("rev-list", "--count", "HEAD", "--not", theirs).to_i }.positive?
      end

      # One version of a file, in a commit `origin` does not have.
      #
      # @!attribute [r] path
      #   @return [String] relative to the profile
      # @!attribute [r] commit
      #   @return [String] the start of its name
      # @!attribute [r] blob
      #   @return [String] what git calls the content
      Version = Data.define(:path, :commit, :blob)

      # @return [Array<Version>] every version of every file that a push would send, as of the last push, pull or fetch
      # @raise [ConfigError] when git cannot tell
      def unpushed_files
        return [] unless head

        tokens = read("-c", "log.showRoot=true", "log", "-z", "--format=%h", "--raw", "--no-abbrev", "--no-renames", "--no-ext-diff", "-m",
                      "--diff-filter=AMT", "HEAD", "--not", "--remotes=origin").split("\0").each
        commit = nil
        found = []
        loop do
          token = tokens.next.strip
          change = token.match(/\A:\d+ (?<mode>\d+) \h+ (?<blob>\h+) [AMT]\z/)
          next (commit = token unless token.empty?) unless change

          path = tokens.next
          found << Version.new(path:, commit: commit[0, 10], blob: change[:blob]) unless GITLINK.start_with?(change[:mode])
        end
        found
      end

      # Reads what each version holds, and each blob once, however many
      # commits hold it. See {Contents} for how few git processes that takes.
      #
      # @param versions [Array<Version>]
      # @yieldparam version [Version] each of them, those of one blob after each other
      # @yieldparam bytes [String] what it holds, as a binary string
      # @return [void]
      # @raise [ConfigError] when git cannot tell, or does not have one of them
      def each_content(versions)
        holders = versions.group_by(&:blob)
        contents = Contents.new { |*arguments, stdin:| expect!(git(*arguments, stdin:), "read the state of") }
        contents.each(holders.keys) { |blob, bytes| holders[blob].each { yield it, bytes } }
      end

      # @return [String, nil] the commit HEAD names; nil before the first one
      def head = here.head { answer("rev-parse", "--verify", "--quiet", "HEAD") }

      # Refuses what a commit would record wrongly without git failing: a
      # merge left unresolved, since `git add --all` marks it as resolved,
      # markers included, and a repository inside the profile, of which git
      # records an empty link and none of its files.
      #
      # @return [void]
      # @raise [ConfigError] naming the paths and what to do
      def committable!
        refuse_conflicts!
        refuse_nested_repositories!
      end

      # Commits everything in the working tree, or only the paths named: then
      # whatever else is changed or staged stays as it is.
      #
      # @param message [String]
      # @param only [Array<String>] files and folders relative to the profile; everything when empty
      # @return [void]
      # @raise [ConfigError] when the profile is not {#committable!}, when `only` is given during an
      #   unfinished merge or cherry-pick, or when git cannot stage or commit
      def commit(message: MESSAGE, only: [])
        retry_with = command(:commit, message:, only:)
        # git refuses a commit of some files during a merge, and only after they were staged.
        only.empty? ? committable! : settled!("then run: #{retry_with}")
        add, narrowed = pathspecs(only)
        expect!(git(*LITERAL, "add", *add), "commit", retry_with:)
        expect!(git(*LITERAL, "-c", "user.useConfigOnly=true", "commit", "--quiet", "-m", message, *narrowed), "commit", retry_with:)
      end

      # Asks `origin` first what it has, and refuses to send it again what it
      # dropped. When origin cannot be reached, what git last saw of it stands,
      # and the push says what failed.
      #
      # @return [void]
      # @raise [Dropped] when origin dropped commits that HEAD still has
      # @raise [ConfigError] when git cannot push
      def push
        refuse_republishing!(tracked(ask: true), lead: "nothing was pushed")
        result = git("push", "--quiet", "-u", "origin", "HEAD")
        behind = result[1].include?("[rejected]")
        expect!(result, "push", retry_with: behind ? "#{reconcile} && #{command(:push)}" : command(:push))
      end

      # Refuses to pull where git would replace an ignored file without a
      # word: before the first commit it ignores `--no-overwrite-ignore`.
      #
      # @return [void]
      # @raise [ConfigError] when the profile has no commit
      def pullable!
        return if head

        raise ConfigError, "your profile has no commit yet, and a pull could replace files in it. " \
                           "Move #{directory} aside and fetch your profile with `dota local clone REPO`"
      end

      # Fetches the checked-out branch, and changes nothing else.
      #
      # @return [String] the commit `origin` has for it
      # @raise [ConfigError] when no branch is checked out, or origin cannot be reached
      def fetch_branch
        expect!(git("fetch", "--quiet", "origin", branch), "pull", retry_with: command(:pull))
        read("rev-parse", "--verify", "FETCH_HEAD").strip
      end

      # Moves the branch forward to a commit, or fails: it never merges, and
      # never rebases, whatever git's configuration says. A pull is a fetch and
      # this, because `git pull` replaces an ignored file, such as `.env`, when
      # `origin` adds one of that name.
      #
      # @param commit [String]
      # @param retry_with [String] the command to run when it fails
      # @return [void]
      # @raise [ConfigError] when it cannot be fast-forwarded, or a file here is in the way
      def fast_forward(commit, retry_with: command(:pull))
        expect!(git("merge", "--quiet", *FAST_FORWARD[..-2], commit), "pull", retry_with:)
      end

      # @param older [String] a commit
      # @param newer [String] a commit
      # @return [Boolean] whether newer has everything older has
      def ancestor?(older, newer)
        here.ancestor?(older, newer) { git("merge-base", "--is-ancestor", older, newer).last.success? }
      end

      # @param one [String] a commit
      # @param other [String] a commit
      # @return [String, nil] the last commit both have
      def merge_base(one, other)
        here.merge_base(one, other) { answer("merge-base", one, other) }
      end

      # @return [String, nil] the commit of the upstream branch, as of the last push or pull
      def upstream = here.upstream { answer("rev-parse", "--verify", "--quiet", "@{upstream}") }

      # @return [void]
      # @raise [ConfigError] when the index holds unmerged paths
      def refuse_conflicts!
        unmerged = here.conflicts { index_entries("--unmerged").map { it.split("\t", 2).last }.uniq }
        return if unmerged.empty?

        raise ConfigError, "your profile has unresolved merge conflicts: #{unmerged.join(", ")}; resolve them first"
      end

      # Refuses while a merge conflict, a merge or a cherry-pick waits to be finished.
      #
      # @param next_step [String] what to do afterwards
      # @return [void]
      # @raise [ConfigError] naming what is unfinished
      def settled!(next_step)
        refuse_conflicts!
        unfinished = UNFINISHED.find { |ref, _| here.reference(ref) { answer("rev-parse", "--verify", "--quiet", ref) } }
        raise ConfigError, "your profile has an unfinished #{unfinished.last}; finish it first, #{next_step}" if unfinished
      end

      # What `origin` had, HEAD still has, and a rewritten history dropped.
      # git's reflog of the remote branch knows, also after another fetch.
      #
      # @param theirs [String] the commit `origin` has now
      # @return [String, nil] the last such commit; nil when nothing was rewritten, as far as git remembers
      def dropped_by(theirs)
        out, _err, status = git("merge-base", "--fork-point", "refs/remotes/origin/#{branch}", "HEAD")
        out.strip if status.success? && !ancestor?(out.strip, theirs)
      end

      # What {#dropped_by} found, as a person reads it.
      #
      # @param theirs [String] the commit `origin` has now
      # @return [Array<String>] a line per commit origin dropped and HEAD still has, its short name and subject,
      #   newest first; empty when nothing was dropped, as far as git remembers
      # @raise [ConfigError] when git cannot tell
      def dropped(theirs)
        last = dropped_by(theirs)
        last ? read("log", "--no-show-signature", "--format=%h %s", "#{theirs}..#{last}").lines(chomp: true) : []
      end

      # Refuses what would publish again the commits `origin` dropped: a
      # push, or a merge a push would share. Once they are dropped here too,
      # or pushed by hand, it lets everything through again.
      #
      # @param theirs [String, nil] the commit origin has; nil when git knows of none
      # @param lead [String, nil] what is not done, said first
      # @return [void]
      # @raise [Dropped] naming them, and the commands that drop them here or publish them again
      # @raise [ConfigError] when git cannot tell
      def refuse_republishing!(theirs, lead: nil)
        commits = theirs ? dropped(theirs) : []
        return if commits.empty?

        raise Dropped.new(commits, drop: reconcile(theirs), publish: (command(:push) if ancestor?(theirs, "HEAD")), lead:,
                                   dirty: changes.any? { !it.start_with?("??") })
      end

      # The commit `origin` has for the checked-out branch, as git saw it last,
      # or as origin says when asked. Asking fetches that branch alone; when
      # origin cannot be reached, or lacks the branch, what git saw last stands.
      #
      # @param ask [Boolean] fetch the branch from origin first
      # @return [String, nil] nil when git knows of no such commit, or no branch is checked out
      def tracked(ask: false)
        name = checked_out or return
        ref = "refs/remotes/origin/#{name}"
        git("fetch", "--quiet", "--no-tags", "--no-write-fetch-head", "--no-recurse-submodules", "origin", "+refs/heads/#{name}:#{ref}") if ask
        here.reference(ref) { answer("rev-parse", "--verify", "--quiet", "#{ref}^{commit}") }
      end

      # The command that puts local commits on top of `origin`'s. After a
      # rewrite it names where they begin: a plain rebase would bring back what
      # was dropped, once git forgot that `origin` ever had it.
      #
      # @param theirs [String, nil] the commit `origin` has, when it was fetched
      # @return [String]
      def reconcile(theirs = nil)
        dropped = theirs && dropped_by(theirs)
        return "git -C #{directory.shellescape} rebase --onto #{theirs} #{dropped}" if dropped

        "git -C #{directory.shellescape} pull --rebase origin #{branch.shellescape}"
      end

      # Asks git something about the profile, for a question no method here
      # answers.
      #
      # @param arguments [Array<String>] a command that changes nothing in the profile
      # @param what [String] what git is asked to do to the profile, for the message when it cannot
      # @param env [Hash{String => String}] variables to set for it
      # @param stdin [String, nil] what it reads
      # @return [String] what git printed
      # @raise [ConfigError] when git cannot tell
      def read(*, what: "read the state of", env: {}, stdin: nil) = expect!(git(*, env:, stdin:), what).first

      # Brings what git knows of `origin`'s branches up to date, and nothing
      # else: branches origin no longer has are forgotten, local ones and tags
      # stay. Afterwards `--remotes=origin` is what origin has now.
      #
      # @return [void]
      # @raise [ConfigError] when origin cannot be reached
      def fetch
        expect!(git("-c", "fetch.pruneTags=false", "-c", "remote.origin.pruneTags=false", "fetch", "--quiet", "--prune", "--no-tags", "--no-write-fetch-head",
                    "--no-recurse-submodules", "origin", "+refs/heads/*:refs/remotes/origin/*"),
                "reach the origin of", retry_with: "git -C #{directory.shellescape} fetch origin")
      end

      # Asks `origin` itself which tags it has.
      #
      # @return [Array<String>] the tags here that origin does not have, or has with another commit or message
      # @raise [ConfigError] when origin cannot be reached
      def unpushed_tags
        return [] if tags.empty?

        (tags - read("ls-remote", "--tags", "origin", what: "reach the origin of").lines(chomp: true)).map { it.split("\trefs/tags/", 2).last }
      end

      # @return [Array<String>] a line per tag: the object it names, a tab, its full name
      # @raise [ConfigError] when git cannot tell
      def tags = here.tags { read("for-each-ref", "--format=%(objectname)%09%(refname)", "refs/tags").lines(chomp: true) }

      # @param revision [String]
      # @param without [String] a pattern of references
      # @return [Integer] how many commits it reaches and they do not
      # @raise [ConfigError] when git cannot tell
      def count(revision, without:)
        here.count(revision, without:) { read("rev-list", "--count", revision, "--not", "--glob=#{without}").to_i }
      end

      # @param minimum [String] such as `2.29`
      # @return [void]
      # @raise [ConfigError] when git is older, or does not say what it is
      def require_version!(minimum)
        out, = runner.capture("git", "version")
        version = out[/\d+(\.\d+)+/]
        return if version && Gem::Version.new(version) >= Gem::Version.new(minimum)

        raise ConfigError, "git #{minimum} or newer is needed, and this is #{version ? "git #{version}" : "one that does not say its version"}"
      rescue Errno::ENOENT
        raise ConfigError, "git #{minimum} or newer is needed, and git is not on PATH"
      end

      # @param step [Symbol] :commit, :commit_staged (what the index holds), :unstage, :push or :pull
      # @param message [String] for :commit
      # @param only [Array<String>] for :commit, as in {#commit}; for :unstage, the files
      # @return [String] the step as a person would type it
      def command(step, message: MESSAGE, only: [])
        git = "git -C #{directory.shellescape}"
        case step
        when :commit
          add, narrowed = pathspecs(only)
          "#{git} add #{add.shelljoin} && #{git} #{["commit", "-m", message, *narrowed].shelljoin}"
        when :commit_staged then "#{git} commit"
        when :unstage then "#{git} #{["restore", "--staged", "--", *only].shelljoin}"
        when :push then "#{git} push -u origin HEAD"
        when :pull then "#{git} fetch origin #{branch.shellescape} && #{git} merge #{FAST_FORWARD.join(" ")}"
        end
      end

      private

      # @return [String]
      attr_reader :directory

      # @return [Sources::Runner]
      attr_reader :runner

      # @param only [Array<String>]
      # @return [Array(Array<String>, Array<String>)] what `git add` and `git commit` take to commit those files, or everything
      def pathspecs(only) = only.empty? ? [["--all"], []] : [["--", *only], ["--only", "--", *only]]

      # @overload git(*arguments, **options)
      #   @param arguments [Array<String>] everything after `git -C <profile>`
      #   @param options [Hash] as {Sources::Runner#capture} takes them
      # @return [Array(String, String, Process::Status)]
      # @raise [ConfigError] when git is not installed, or would use another repository
      def git(*, **)
        own_repository!
        runner.capture("git", "-C", directory, *, **)
      rescue Errno::ENOENT
        raise ConfigError, "git is not on PATH"
      end

      # The profile's repository, for a question that is answered without
      # starting git. Each is asked with git's own way to answer it.
      #
      # @return [Libgit]
      # @raise [ConfigError] when git would use another repository
      def here
        own_repository!
        @here ||= Libgit.new(directory)
      end

      # @param arguments [Array<String>] a question to git
      # @return [String, nil] what it printed; nil when it says no
      def answer(*)
        out, _err, status = git(*)
        out.strip if status.success?
      end

      # @return [void]
      # @raise [ConfigError] when git would use another repository than the profile
      def own_repository!
        return if @own_repository

        OwnRepository.verify!(directory, runner:, remedy: "repair #{File.join(directory, ".git")}, or move the profile aside " \
                                                          "and fetch it with `dota local clone REPO`")
        @own_repository = true
      end

      # @return [String, nil] the checked-out branch; nil on a detached HEAD
      def checked_out = here.branch { answer("symbolic-ref", "--quiet", "--short", "HEAD") }

      # @return [String] the checked-out branch
      # @raise [ConfigError] on a detached HEAD
      def branch
        name = checked_out
        return name if name

        raise ConfigError, "your profile has no branch checked out; run `git -C #{directory.shellescape} switch BRANCH` first"
      end

      # @return [void]
      # @raise [ConfigError] when a directory in the profile is a repository that is not a submodule
      def refuse_nested_repositories!
        nested = nested_repositories
        return if nested.empty?

        raise ConfigError, "#{nested.join(", ")}: a git repository of its own inside your profile. git would commit an empty link, " \
                           "and your other machines would get none of its files. Move its .git directory out of the profile to commit " \
                           "the files, or move the whole directory out and name its repository as a `repo:` source"
      end

      # @return [Array<String>] the directories, relative to the profile, that hold a `.git` git would commit as a link
      def nested_repositories
        return [] if Dir.glob("**/.git", File::FNM_DOTMATCH, base: directory) == [".git"]

        others, = expect!(git("ls-files", "-z", "--others", "--exclude-standard"), "read the files of")
        untracked = others.split("\0").select { it.end_with?("/") }.map { it.chomp("/") }
        linked = here.links { index_entries("--stage").select { it.start_with?(GITLINK) }.map { it.split("\t", 2).last } }
        (untracked + (linked - submodules)).select { File.exist?(File.join(directory, it, ".git")) }
      end

      # @return [Array<String>] the paths `.gitmodules` names: links the owner made on purpose
      def submodules
        out, = git("config", "-z", "--file", File.join(directory, ".gitmodules"), "--get-regexp", "^submodule\\..*\\.path$")
        out.split("\0").map { it.split("\n", 2).last }
      end

      # @param which [String] a filter of `git ls-files`
      # @return [Array<String>] its `mode object stage<TAB>path` entries
      # @raise [ConfigError] when git cannot read the index
      def index_entries(which) = expect!(git("ls-files", "-z", which), "read the files of").first.split("\0")

      # @param result [Array(String, String, Process::Status)]
      # @param what [String] what git was asked to do to the profile
      # @param retry_with [String, nil] the command to run by hand, for a step such as a commit; nil
      #   for a question, whose answer may be what a file holds and is never told
      # @return [Array(String, String, Process::Status)] result, when git succeeded
      # @raise [ConfigError] with git's reason, when it failed
      def expect!(result, what, retry_with: nil)
        out, err, status = result
        return result if status.success?

        reasons = [err, (out if retry_with)].map { Checkout.redact(it).strip }
        raise ConfigError, "git could not #{what} your profile: #{reasons.find { !it.empty? } || ending(status)}#{"\nto retry: #{retry_with}" if retry_with}"
      end

      # @param status [Process::Status]
      # @return [String] how git ended, for when it gave no reason
      def ending(status)
        status.signaled? ? "git was killed by SIG#{Signal.signame(status.termsig)}" : "git exited #{status.exitstatus}"
      end
    end
  end
end
