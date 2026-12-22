# frozen_string_literal: true

require "fileutils"

# A `git` that lists the worktrees one line at a time, as on a busy machine or
# in a repository with many. Under `pipefail`, a script that pipes the list to
# a reader which stops early then ends with 141, a SIGPIPE, and no message.
module SlowGit
  module_function

  # @param dir [String] where to put it; created
  # @return [String] a PATH that finds it first
  def path(dir)
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "git"), <<~SH, perm: 0o755)
      #!/usr/bin/env bash
      [[ " $* " == *" worktree list "* ]] || exec #{HermeticGit::GIT} "$@"
      #{HermeticGit::GIT} "$@" | while IFS= read -r line; do printf '%s\\n' "$line" || exit 141; sleep 0.05; done
    SH
    [dir, ENV.fetch("PATH")].join(File::PATH_SEPARATOR)
  end
end
