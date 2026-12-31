# frozen_string_literal: true

module Integration
  # One thing broken in the gem on purpose, and the check that must notice it.
  #
  # @!attribute [r] step
  #   @return [String] a name in {Journey::STEPS}, or "setup" for what comes before them
  # @!attribute [r] check
  #   @return [String] the check that must fail, and be the first to
  # @!attribute [r] file
  #   @return [String] the file to break, relative to the checkout
  # @!attribute [r] from
  #   @return [String] what it says now, exactly once
  # @!attribute [r] to
  #   @return [String] what it says when broken
  Mutation = Data.define(:step, :check, :file, :from, :to) do
    # @param root [String] a checkout
    # @return [String, nil] why this edit cannot be made there, and what to do; nil when it can
    def stale(root)
      target = File.join(root, file)
      count = File.read(target).scan(from).size if File.file?(target)
      return if count == 1

      "#{count ? "#{file} says #{from.inspect} #{count} times, not once" : "#{file} is gone"}.\n" \
        "integration/mutations.rb replaces that text with #{to.inspect}, to prove that this check of the integration test can fail:\n  " \
        "#{step}: #{check}\n" \
        "Your change is not wrong: update that entry to an edit that still breaks what the check looks at, then run `just integration-mutations`."
    end
  end

  # @return [String] the check that ends every step. It is one piece of code, so breaking it once is enough
  INVARIANT = "every file the user made is as they left it"

  # Step => check => one or more [file, from, to]. `bin/integration-mutations`
  # makes each edit alone, in a copy of the checkout, and fails when the check
  # stays green or when a check has no edit here.
  #
  # @return [Array<Mutation>]
  MUTATIONS = {
    "setup" => {
      "dota is the one this gem installed" => [
        ["dot-agent.gemspec", "spec.executables = spec.files.grep(%r{\\Aexe/}) { |f| File.basename(f) }", 'spec.executables = ["pr-review-labels"]']
      ],
      "pr-review-labels is the one this gem installed" => [
        ["dot-agent.gemspec", "spec.executables = spec.files.grep(%r{\\Aexe/}) { |f| File.basename(f) }", 'spec.executables = ["dota"]']
      ]
    },
    "generate" => {
      "the profile says it is one" => [["resources/profile/.dot-agent.yml", "type: personal-profile", "type: other"]],
      "it has no configuration yet" => [
        ["lib/dot/agent/generator.rb", "FileUtils.cp(paths.config_schema, File.dirname(paths.config_file))",
         'FileUtils.cp(paths.config_schema, File.dirname(paths.config_file)); File.write(paths.config_file, "")']
      ],
      "everything in it is committed" => [["lib/dot/agent/publish/committer.rb", '"add", "--all"', '"add", ".dot-agent.yml"']],
      "the remote holds that commit" => [
        ["lib/dot/agent/publish/run.rb", "              publish\n",
         "              publish\n            Git.new.call(\"-C\", directory, \"commit\", \"--quiet\", \"--allow-empty\", \"-m\", \"Late\")\n"]
      ]
    },
    "configure" => {
      "dota install exits 78" => [["lib/dot/agent/sources/configuration_file.rb", "lost! unless File.file?(path)", ""]],
      "install without a configuration changes nothing" => [
        ["lib/dot/agent/cli/install.rb", "sources.ready!", 'Dir.mkdir(File.join(paths.agents, "early")); sources.ready!']
      ],
      "the minimal configuration names no source" => [["lib/dot/agent/configure/shaper.rb", 'when "drop" then nil', 'when "drop" then entry']],
      "the configuration names the four sources" => [
        ["lib/dot/agent/configure/walk.rb", "shape(chosen) : given", 'shape(chosen) : given.merge("sources" => given["sources"].first(3))']
      ],
      "the one it replaced is saved beside it" => [["lib/dot/agent/configure/writer.rb", "back_up if File.exist?(file)", ""]]
    },
    "install" => {
      INVARIANT => [
        ["lib/dot/agent/linker/run.rb", "          footer(context.tally.summary)",
         '          FileUtils.rm_f(File.join(paths.claude, "settings.json")); footer(context.tally.summary)']
      ],
      "the instructions that were there are saved beside the link, once" => [
        ["lib/dot/agent/linker/backup.rb", "FileUtils.mv(target, saved)", "FileUtils.rm(target)"]
      ],
      "~/.agents/skills holds the four skills, those about dota and the older one" => [
        ["lib/dot/agent/sources/skill_fanout.rb", "kept, dropped = dirs.partition { source.wants?(kind, File.basename(it)) }", "kept, dropped = dirs, []"]
      ],
      "the upstream skill came whole" => [["lib/dot/agent/copier/tree.rb", '[".git"]', '[".git", "notes.md"]']],
      "the gem's skill is the one it ships" => [
        ["lib/dot/agent/copier/tree.rb", "FileUtils.cp(from, to)", 'FileUtils.cp(from, to); File.write(to, "x", mode: "a") if from.include?("pr-review-cycle")']
      ],
      "the profile's skill, plugin and context are copies of the profile's" => %w[/enigma/ /hut-eight/ /context/].map do |part|
        ["lib/dot/agent/copier/tree.rb", "FileUtils.cp(from, to)", "FileUtils.cp(from, to); File.write(to, \"x\", mode: \"a\") if from.include?(\"#{part}\")"]
      end,
      "~/.agents holds real files, no links" => [
        ["lib/dot/agent/copier/tree.rb", "FileUtils.cp(from, to)", 'from.include?("/context/") ? File.symlink(from, to) : FileUtils.cp(from, to)']
      ],
      "Claude finds every skill" => [
        ["lib/dot/agent/linker/shared_folders.rb", "children(source).select { File.exist?(File.join(source, it)) }", 'children(source).reject { it == "enigma" }']
      ],
      "~/.agents/bin holds the four scripts, ready to run" => [
        ["lib/dot/agent/copier/tree.rb", "& 0o7777", "& 0o600"],
        ["lib/dot/agent/copier/table.rb", 'File.join(paths.resources, "bin", "*")', 'File.join(paths.resources, "bin", "create-*")']
      ],
      "~/AGENTS.md is the one AGENTS.md" => [["lib/dot/agent/linker/instructions.rb", 'File.join(paths.home, "AGENTS.md"),', ""]],
      "~/.claude/CLAUDE.md is the one AGENTS.md" => [
        ["lib/dot/agent/linker/link.rb", "            Backup.new(context).call(dest, label)", "            return Backup.new(context).call(dest, label)"]
      ],
      "~/.codex/AGENTS.md is the one AGENTS.md" => [["lib/dot/agent/linker/instructions.rb", 'File.join(paths.codex, "AGENTS.md"),', ""]],
      "~/.config/AGENTS.md is the one AGENTS.md" => [["lib/dot/agent/linker/instructions.rb", 'File.join(paths.home, ".config", "AGENTS.md"),', ""]],
      "~/.config/opencode/AGENTS.md is the one AGENTS.md" => [
        ["lib/dot/agent/linker/instructions.rb", 'File.join(paths.config_home, "opencode", "AGENTS.md"),', ""]
      ],
      "~/.gemini/AGENTS.md is the one AGENTS.md" => [["lib/dot/agent/linker/instructions.rb", 'File.join(paths.home, ".gemini", "AGENTS.md"),', ""]],
      "~/.config/agents/AGENTS.md is the one AGENTS.md" => [
        ["lib/dot/agent/linker/instructions.rb", 'File.join(paths.config_home, "agents", "AGENTS.md")', ""]
      ],
      "~/.codex has the dot-agent skill" => [
        ["lib/dot/agent/own_skills.rb", "File.directory?(it.root) }", "File.directory?(it.root) && !it.root.end_with?(\".codex\") }"]
      ],
      "~/.config/opencode has the dot-agent skill" => [
        ["lib/dot/agent/own_skills.rb", "File.directory?(it.root) }", "File.directory?(it.root) && !it.root.end_with?(\"opencode\") }"]
      ],
      "~/.gemini/config has the dot-agent skill" => [
        ["lib/dot/agent/own_skills.rb", "File.directory?(it.root) }", "File.directory?(it.root) && !it.root.end_with?(\".gemini\") }"]
      ],
      "the agent and the executable are installed" => [
        ["lib/dot/agent/sources/toolbox.rb", "Vocabulary::TOOL_KINDS.each", "Vocabulary::TOOL_KINDS.first(1).each"]
      ]
    },
    "reinstall" => {
      "each installer ran once" => [["lib/dot/agent/sources/toolbox.rb", "if here && !reinstall", "if false"]],
      "every file, mode and link is as it was" => [
        ["lib/dot/agent/copier.rb", "        footer(summary)\n", "        footer(summary)\n        File.write(File.join(paths.agents, \"stamp\"), Time.now.to_f.to_s)\n"]
      ]
    },
    "invalid_configuration" => {
      "dota local commit exits 78" => [["lib/dot/agent/local/commit.rb", "ConfigurationCheck.call(paths:, reporter:)", ""]],
      "it names the bad key" => [
        ["lib/dot/agent/local/commit.rb", "ConfigurationCheck.call(paths:, reporter:)",
         'begin; ConfigurationCheck.call(paths:, reporter:); rescue ConfigError; raise ConfigError, "invalid"; end']
      ],
      "nothing is committed or staged" => [
        ["lib/dot/agent/local/commit.rb", "ConfigurationCheck.call(paths:, reporter:)", "git.commit(message:); ConfigurationCheck.call(paths:, reporter:)"],
        ["lib/dot/agent/local/commit.rb", "ConfigurationCheck.call(paths:, reporter:)",
         'system("git", "-C", paths.profile, "add", "--all"); ConfigurationCheck.call(paths:, reporter:)']
      ],
      "the file stays as it was left" => [
        ["lib/dot/agent/local/commit.rb", "ConfigurationCheck.call(paths:, reporter:)",
         'begin; ConfigurationCheck.call(paths:, reporter:); rescue ConfigError; File.write(paths.config_file, ""); raise; end']
      ]
    },
    "commit" => {
      "it has the message" => [["lib/dot/agent/local/commit.rb", "git.commit(message:)", "git.commit"]],
      "nothing is left to commit" => [["lib/dot/agent/profile_git.rb", 'git(*LITERAL, "add", *add)', 'git("add", "config", "src")']],
      "the configuration, the skill, the plugin and the file manifest are in it" =>
        %w[config/configuration.yml src/skills/enigma/ src/plugins/hut-eight/ config/file-manifest.csv].map do |ignored|
          ["resources/profile/.gitignore", ".DS_Store\n", ".DS_Store\n#{ignored}\n"]
        end,
      "the saved configuration is not" => [["resources/profile/.gitignore", "config/*.backup.on.*\n", ""]],
      "the remote does not have it yet" => [["lib/dot/agent/local/commit.rb", "git.commit(message:)", "git.commit(message:); git.push"]]
    },
    "push" => {
      "the remote holds the commit" => [["lib/dot/agent/local/push.rb", "git.push", ""]]
    },
    "clone" => {
      "it is the commit that was pushed" => [
        ["lib/dot/agent/checkout/run.rb", "          move_into_place(scratch)\n",
         "          system(\"git\", \"-C\", scratch, \"commit\", \"--quiet\", \"--allow-empty\", \"-m\", \"Extra\")\n          move_into_place(scratch)\n"]
      ],
      "the instructions that were there are saved beside the link, once" => [
        ["lib/dot/agent/linker/backup.rb", "FileUtils.mv(target, saved)", 'target.include?("/laptop/") ? FileUtils.rm(target) : FileUtils.mv(target, saved)']
      ],
      "the file manifest already lists all of it, and the profile stays clean" => [
        ["lib/dot/agent/file_manifest/writer.rb", "Table.generate(rows.sort_by(&:to_a))",
         "Table.generate(profile.include?('/laptop/') ? rows.reverse : rows.sort_by(&:to_a))"]
      ],
      "skills, plugins, context and AGENTS.md are the same on both machines" => [
        *%w[/bombe/ /hut-eight/ /context/].map do |part|
          ["lib/dot/agent/copier/tree.rb", "FileUtils.cp(from, to)",
           "FileUtils.cp(from, to); File.write(to, \"x\", mode: \"a\") if to.include?(\"/laptop/.agents/\") && from.include?(\"#{part}\")"]
        end,
        ["lib/dot/agent/copier/placer.rb", "SafePath.write_atomically(target, entry.text)",
         'SafePath.write_atomically(target, target.include?("/laptop/") ? "x" : entry.text)']
      ]
    },
    "pull" => {
      "dota local pull exits 78" => [["lib/dot/agent/local/reunion.rb", "foreign.empty? ? files : raise(Foreign, foreign)", "files"]],
      "the profile did not move" => [
        ["lib/dot/agent/local/pull.rb", "git.pullable!\n", "git.pullable!\n          git.fast_forward(git.fetch_branch) if git.changed?\n"]
      ],
      "the edit is as it was" => [
        ["lib/dot/agent/local/pull.rb", "git.pullable!\n",
         "git.pullable!\n          File.write(File.join(paths.profile, \"context/how-i-like-to-work.md\"), \"x\") if git.changed?\n"]
      ],
      "the second machine has the commit" => [["lib/dot/agent/local/reunion.rb", "git.fast_forward(commit, retry_with:)", ""]],
      "the changed skill is installed where it was changed" => [
        ["lib/dot/agent/cli/install.rb", "following: listing.following,", ""]
      ],
      "the changed skill is installed on the second machine" => [
        ["lib/dot/agent/cli/install.rb", "following: listing.following,", 'following: paths.home.end_with?("laptop") ? [] : listing.following,']
      ],
      "the profile stays clean" => [
        ["lib/dot/agent/file_manifest/writer.rb", "Table.generate(rows.sort_by(&:to_a))",
         "Table.generate(profile.include?('/laptop/') && File.read(File.join(profile, 'src/skills/enigma/SKILL.md')).include?('Improved') ? " \
         "rows.reverse : rows.sort_by(&:to_a))"]
      ]
    },
    "refresh" => {
      "the changed skill is updated, and the file dropped from it is gone" => [
        ["lib/dot/agent/sources/clone.rb", "fetched? && checkout?(NEWEST)", "true"],
        ["lib/dot/agent/copier/tree.rb", "          File.rename(scratch, to)\n",
         "          FileUtils.cp(\"\#{replaced}/notes.md\", scratch) if to.end_with?(\"/bombe\") && File.exist?(\"\#{replaced}/notes.md\")\n          " \
         "File.rename(scratch, to)\n"]
      ],
      "the new skill is there, for Claude too" => [
        ["lib/dot/agent/cli/refresh.rb", "Linker.new(paths:, reporter:, dry_run:, selection: link_selection(paths)).call", ""]
      ],
      "the withdrawn skill is gone, and so is its link" => [
        ["lib/dot/agent/copier/placer.rb", "erase(path) unless dry_run", ""],
        ["lib/dot/agent/linker/pruner.rb", "FileUtils.rm_f(stale)", ""]
      ],
      "no installer ran" => [["lib/dot/agent/sources.rb", "assemble(dry_run:, executables: false, newest: true)",
                              "assemble(dry_run:, executables: true, refetch: true, newest: true)"]]
    },
    "edited_skill" => {
      "refresh leaves it alone" => [
        ["lib/dot/agent/copier/placer.rb", "return keep(name) unless overwrite", "return bring_up_to_date(entry, item, dest, name) unless overwrite"]
      ],
      "install leaves it alone" => [
        ["lib/dot/agent/cli/install.rb", "Copier.new(paths:, reporter:, dry_run:, overwrite:,",
         "Copier.new(paths:, reporter:, dry_run:, overwrite: true,"]
      ],
      "--overwrite saves the edit under ~/.agents/.backups, once" => [
        ["lib/dot/agent/copier.rb", "FileUtils.mv(path, saved)", "FileUtils.rm_rf(path)"]
      ],
      "and installs the third edition" => [
        ["lib/dot/agent/copier/placer.rb", "          saved = set_aside(entry.label, dest)\n          copy_item(entry, item, dest) unless dry_run\n",
         "          saved = set_aside(entry.label, dest)\n"]
      ]
    },
    "catch_up" => {
      "install leaves a skill of another repository as it is" => [
        ["lib/dot/agent/copier/placer.rb", "unless overwrite || follows?(entry, name)", "if false"]
      ],
      "and names what is not at the recorded commit, and what brings it there" => [["lib/dot/agent/file_manifest/report.rb", "elsewhere(recorded)", ""]],
      "install --overwrite gives both machines the same skills" => [
        ["lib/dot/agent/cli/install.rb", "overwrite:, selection:, held:", "overwrite: overwrite && !paths.home.end_with?(\"laptop\"), selection:, held:"]
      ],
      "the file manifest already says so, and the profile stays clean" => [
        ["lib/dot/agent/file_manifest/writer.rb", "Table.generate(rows.sort_by(&:to_a))",
         "Table.generate(profile.include?('/laptop/') && rows.any? { it.path.include?('/lorenz/') } ? rows.reverse : rows.sort_by(&:to_a))"]
      ]
    },
    "pull_past_manifest" => {
      "the second machine has the commit, though its own manifest was not committed" => [
        ["lib/dot/agent/local/reunion.rb", "git.fast_forward(commit, retry_with:)", "git.fast_forward(commit, retry_with:) if files.empty?"]
      ],
      "the manifest has the rows of both" => [["lib/dot/agent/shared_files/rows.rb", " | (here - base)", ""]],
      "a refresh settles them, and leaves nothing to commit" => [
        ["lib/dot/agent/file_manifest/writer.rb", "Table.generate(rows.sort_by(&:to_a))",
         "Table.generate(profile.include?('/laptop/') && rows.any? { it.path.include?('/typex/') } ? rows.reverse : rows.sort_by(&:to_a))"]
      ],
      "commits on both sides are merged, and both are kept" => [
        ["lib/dot/agent/local/versions.rb", '"-p", "HEAD", "-p", theirs', '"-p", theirs, "-p", "HEAD"']
      ],
      "both machines have the same profile again" => [
        ["lib/dot/agent/local/reunion.rb", "git.fast_forward(commit, retry_with:)", 'git.fast_forward(commit, retry_with:) unless profile.include?("/desk/")']
      ]
    },
    "dropped_commit" => {
      "dota local push exits 78" => [["lib/dot/agent/profile_git.rb", "refuse_republishing!(tracked(ask: true)", "refuse_republishing!(tracked"]],
      "origin still lacks the commit" => [
        ["lib/dot/agent/profile_git.rb", "raise Dropped.new(commits, drop:", "git(\"push\", \"--quiet\", \"origin\", \"HEAD\")\n        raise Dropped.new(commits, drop:"]
      ],
      "dota local pull exits 78" => [["lib/dot/agent/local/pull.rb", "git.refuse_republishing!(theirs)\n", ""]],
      "the pull names the commit origin dropped, and keeps it" => [["lib/dot/agent/profile_git/dropped.rb", "origin dropped \#{one", "origin lost \#{one"]],
      "the command it gives drops it here too" => [["lib/dot/agent/profile_git.rb", "rebase --onto \#{theirs} \#{dropped}", "rebase --onto \#{theirs} \#{theirs}"]]
    },
    "gather" => {
      "-n lists the three skills" => [["lib/dot/agent/gather/finder.rb", "*group.map(&:path).reject { File.symlink?(it) }", "*group.map(&:path)"]],
      "-n changes nothing" => [
        ["lib/dot/agent/gather/registration.rb", "would be added to the configuration's sources\") if dry_run", "would be added to the configuration's sources\").then { write } if dry_run"]
      ],
      "it took the three, and none that dota installed" => [["lib/dot/agent/gather/finder.rb", "if installed_by_dota?(best, group)", "if false"]],
      "a skill came whole" => [
        ["lib/dot/agent/gather/vault.rb", "return if SafePath.content_fingerprint(to) == row.sha256", 'return FileUtils.rm_rf(File.join(to, "tables"))']
      ],
      "the configuration has their source, and every line it had" => [
        ["lib/dot/agent/gather/registration.rb", "ConfigurationText.new(before).add_sources(entries)", 'YAML.dump(document.merge("sources" => document["sources"] + entries))']
      ],
      "nothing is committed without a yes" => [["lib/dot/agent/profile_sync.rb", "@only = only.to_a", "@only = only.to_a; yes ||= !only.nil?"]],
      "install gives a gathered skill to the other agents" => [
        ["lib/dot/agent/gather/registration.rb", '"local" => local }', '"local" => local, "exclude_skills" => "/turingery/" }']
      ],
      "the file manifest lists every gathered file under the new source" => [
        ["lib/dot/agent/gather/registration.rb", 'wanted << ["vendor-skills",', 'wanted << ["gathered",']
      ],
      "another install leaves both profiles clean" => [
        ["lib/dot/agent/file_manifest/writer.rb", "Table.generate(rows.sort_by(&:to_a))",
         "Table.generate(File.file?(file) && File.read(file).include?('/turingery/') ? rows.sort_by(&:to_a).reverse : rows.sort_by(&:to_a))"]
      ],
      "the second machine has it too" => [
        ["lib/dot/agent/copier/placer.rb", "def copy_new(entry, item, dest, name)\n",
         "def copy_new(entry, item, dest, name)\n          return :new if agents.include?(\"/laptop/\") && name == \"skills/turingery\"\n\n"]
      ]
    },
    "purge" => {
      "-n lists the skills dota did not write" => [
        ["lib/dot/agent/purge/plan.rb", "place.items.reject { record.wrote?(it.path) }", "place.items.reject { record.installed?(it.path) }"]
      ],
      "-n lists nothing that dota wrote" => [["lib/dot/agent/purge/plan.rb", "place.items.reject { record.wrote?(it.path) }", "place.items"]],
      "dota local purge --reset-my-environment --backup exits 64" => [
        ["lib/dot/agent/purge.rb", "unless prompt || dry_run", "if false"],
        ["lib/dot/agent/purge.rb", "Pass -n to only look\" unless prompt || dry_run", "Pass -n to only look\" if false\n        return if prompt.nil? && !dry_run"]
      ],
      "with nobody at a terminal it changes nothing, and neither does -n" => [
        ["lib/dot/agent/purge.rb", "found.each { show(it) }", "found.each { show(it) }\n        Backup.create(paths:, plans: found)"]
      ],
      "the skill that got a yes is gone" => [
        ["lib/dot/agent/purge/eraser.rb", "def call(plans) = plans.flat_map { |plan| erase(plan) + uninstall(plan) }", "def call(plans) = plans.flat_map { |plan| uninstall(plan) }"]
      ],
      "it is in the backup, whole" => [
        ["lib/dot/agent/purge.rb", "saved = Backup.create(paths:, plans: chosen) if backup",
         "saved = Backup.create(paths:, plans: chosen) if backup\n        FileUtils.rm_rf(Dir.glob(File.join(saved.directory, \"**/tables\"), File::FNM_DOTMATCH))"]
      ],
      "the ones that did not are as they were" => [["lib/dot/agent/purge.rb", "found.select { confirmed?(it, backup:) }", "found.each { confirmed?(it, backup:) }"]],
      "RESTORE.txt puts it back" => [["lib/dot/agent/purge/backup.rb", "File.write(File.join(directory, RESTORE), script)", "File.write(File.join(directory, RESTORE), \"exit 0\\n\")"]]
    },
    "recorded_commits" => {
      "install brings nothing that was published since" => [
        ["lib/dot/agent/sources.rb", "= assemble(dry_run:, refetch:, executables:)", "= assemble(dry_run:, refetch:, executables:, newest: true)"]
      ],
      "refresh does" => [
        ["lib/dot/agent/sources/clone.rb", "fetched? && checkout?(NEWEST)",
         "fetched? && (here(\"cat-file\", \"-e\", \"\#{NEWEST}:skills/turing\").last.success? || checkout?(NEWEST))"]
      ],
      "the second machine installs what the first one has, not the newest" => [
        ["lib/dot/agent/sources/clone.rb", "(found?(wanted) && checkout?(wanted))", "(found?(wanted) && fetched? && checkout?(checkout.dir.include?(\"/laptop/\") ? NEWEST : wanted))"]
      ],
      "and its profile stays clean, the recorded commit included" => [
        ["lib/dot/agent/sources/commits.rb", "= Table.generate(kept(sources))",
         "= Table.generate(kept(sources)) + (profile.include?('/laptop/') && " \
         "File.read(File.join(profile, 'config/file-manifest.csv')).include?('/turing/') ? \"\\n\" : '')"]
      ]
    },
    "concept" => {
      "explain prints the document" => [
        ["lib/dot/agent/cli/concept/explain.rb", "Dot::Agent::Concept.explain(paths:, out:, reporter:, formats:, output:, overwrite:)", 'out.puts("How dota works")']
      ],
      "show draws the flowcharts" => [
        ["lib/dot/agent/cli/concept/show.rb", "Dot::Agent::Concept.show(paths:, out:, reporter:)", 'out.puts("dota install")']
      ],
      "neither writes anything" => [
        ["lib/dot/agent/cli/concept/show.rb", "Dot::Agent::Concept.show(paths:, out:, reporter:)",
         'Dot::Agent::Concept.show(paths:, out:, reporter:).then { File.write(File.join(paths.home, "drawn"), "") }']
      ],
      "explain -o saves the document as Markdown" => [
        ["lib/dot/agent/concept/destination.rb", "SafePath.write_atomically(target, content,", 'SafePath.write_atomically(target, "",']
      ]
    },
    "hooks" => {
      "Claude Code runs the profile's script, beside the user's own hook and settings" => [
        ["lib/dot/agent/hooks/target.rb", 'File.join(paths.claude, "settings.json")', 'File.join(paths.claude, "hooks.json")'],
        ["lib/dot/agent/hooks/settings_file.rb", "document = Document.parse(before, label)", "document = Document.parse(nil, label)"],
        ["lib/dot/agent/hooks/scripts.rb", 'File.join(profile, handler["script"])', 'handler["script"]']
      ],
      "the settings that were there are saved beside them, once" => [
        ["lib/dot/agent/hooks/settings_file.rb", "SafePath.write_atomically(BackupName.free(path), before, mode:) if before", ""]
      ],
      "Codex runs it" => [["lib/dot/agent/hooks/target.rb", 'File.join(paths.codex, "hooks.json")', 'File.join(paths.codex, "settings.json")']],
      "Grok gets no copy, since it reads Claude Code's settings" => [
        ["lib/dot/agent/hooks/neighbour.rb", "settled ? theirs.values.compact :", "settled ? [] :"]
      ],
      "Amp, opencode and Pi each get a plugin that runs it" => [
        ["lib/dot/agent/hooks/target.rb", '".config", "amp", "plugins"', '".config", "amp", "plugin"'],
        ["lib/dot/agent/hooks/target.rb", '"opencode", "plugins"', '"opencode", "plugin"'],
        ["lib/dot/agent/hooks/target.rb", '"extensions"', '"extension"']
      ],
      "dota did not run it" => [
        ["lib/dot/agent/hooks/scripts.rb", "entries.map { it.handler.key?", 'system(File.join(profile, "src/hooks/guard.sh")); entries.map { it.handler.key?']
      ],
      "a second run changes nothing" => [
        ["lib/dot/agent/hooks/settings_file.rb", "return if document == Document.parse(before, label)", "return if document == Document.parse(before, label) && !claim"]
      ],
      "dropped from the configuration, it is gone from every agent, and the user's own hook is not" => [
        ["lib/dot/agent/hooks/settings_file.rb", "document.remove(entry)\n", "\n"],
        ["lib/dot/agent/hooks/plugin_file.rb", "text ? replace(before, text) : delete(before)", "replace(before, text) if text"]
      ]
    },
    "remove" => {
      INVARIANT => [
        ["lib/dot/agent/removal.rb", "Eraser.new(plan:, paths:, reporter:).call", "Eraser.new(plan:, paths:, reporter:).call; FileUtils.rm_rf(File.join(paths.claude, \"skills\"))"]
      ],
      "dota local remove --yes exits 78" => [["lib/dot/agent/removal/saved_work.rb", "return backups if precious.empty?", "return backups"]],
      "a profile that is not all on the remote stays, and so does the rest" => [
        ["lib/dot/agent/removal.rb", "seen = profile.check!(offline: dry_run)", "FileUtils.rm_f(paths.agents_md); seen = profile.check!(offline: dry_run)"]
      ],
      "a skill dota recorded but did not write is in ~/.agents/.backups, once" => [
        ["lib/dot/agent/removal/eraser.rb", "saved = Copier.set_aside(agents, File.basename(File.dirname(item)), item)", "saved = item.tap { FileUtils.rm_rf(it) }"]
      ],
      "every file and link dota installed is gone" => [
        ["lib/dot/agent/removal.rb", "Eraser.new(plan:, paths:, reporter:).call", ""]
      ],
      "every hook dota added is gone, and the user's own is still there" => [
        ["lib/dot/agent/removal.rb", "          plan.hooks.remove\n", ""],
        ["lib/dot/agent/removal.rb", "          plan.hooks.remove\n", "          plan.hooks.remove\n          File.write(File.join(paths.claude, \"settings.json\"), \"{}\")\n"]
      ],
      "the profile is gone" => [
        ["lib/dot/agent/removal/profile.rb", "          erase\n          reporter.ok(\"removed the profile", "          File.rename(doomed, path)\n          reporter.ok(\"removed the profile"]
      ]
    }
  }.flat_map do |step, checks|
    checks.flat_map { |check, edits| edits.map { |file, from, to| Mutation.new(step:, check:, file:, from:, to:) } }
  end.freeze
end
