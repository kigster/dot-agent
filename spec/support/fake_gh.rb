# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require_relative "../dot/agent/checkout/profile_repository"

# A `gh` script for a spec to put first on PATH, so the real GitHub CLI, the
# real account and the real network are never reached.
#
# It records every call (one line of arguments) in `<state>/argv.log` and
# answers like gh does for the calls dota makes:
#
# - `api user --hostname github.com --jq .login` prints alan-turing;
# - `repo view SLUG` prints the visibility when `<state>/exists` exists or
#   `repo create` made the repository: PRIVATE, unless `<state>/public` or
#   `<state>/internal` exists. It fails with gh's own "not found" text
#   otherwise, and with an unrelated error when `<state>/view-broken` exists;
# - `repo create SLUG --private` makes a REAL bare repository under
#   `<state>/remotes` and nothing else. It refuses any other arguments, fails
#   with an HTTP error when `<state>/create-fails` exists, and hangs (its pid
#   in `<state>/create.pid`) when `<state>/create-hangs` exists. With
#   `<state>/create-half` it makes the repository, then fails, as one that
#   timed out can;
# - a call that does not name github.com finds nothing when GH_HOST is set;
# - everything fails when `<state>/signed-out` exists.
module FakeGh
  # @return [String] the account the fake is signed in as
  LOGIN = "alan-turing"

  # @return [String] the script, with %<state>s the directory it keeps its state in
  SCRIPT = <<~SH
    #!/bin/sh
    state='%<state>s'
    echo "$@" >> "$state/argv.log"
    [ -f "$state/signed-out" ] && { echo "To get started with GitHub CLI, please run:  gh auth login" >&2; exit 4; }
    # As gh does: without a host it asks GH_HOST, where none of this is.
    case "$1 $2 $3 $4" in
      "repo "*" github.com/"*|"api user --hostname github.com") ;;
      *) [ -n "$GH_HOST" ] && { echo "GraphQL: Could not resolve to a Repository with the name '$3'. (repository)" >&2; exit 1; } ;;
    esac
    slug="${3#github.com/}"
    case "$1 $2" in
      "api user")
        echo %<login>s
        exit 0 ;;
      "repo view")
        [ -f "$state/view-broken" ] && { echo "error connecting to api.github.com" >&2; exit 1; }
        if [ -f "$state/exists" ] || [ -d "$state/remotes/$slug.git" ]; then
          if [ -f "$state/public" ]; then echo PUBLIC; elif [ -f "$state/internal" ]; then echo INTERNAL; else echo PRIVATE; fi
          exit 0
        fi
        echo "GraphQL: Could not resolve to a Repository with the name '$slug'. (repository)" >&2
        exit 1 ;;
      "repo create")
        [ "$4" = "--private" ] && [ $# = 4 ] || { echo "refused: not just a private repository" >&2; exit 2; }
        [ -f "$state/create-hangs" ] && { echo $$ > "$state/create.pid"; exec sleep 30; }
        [ -f "$state/create-fails" ] && { echo "HTTP 502: Bad Gateway (https://api.github.com/user/repos)" >&2; exit 1; }
        mkdir -p "$state/remotes/$slug.git" && git init --quiet --bare "$state/remotes/$slug.git" || exit 1
        [ -f "$state/create-half" ] && { echo "HTTP 504: Gateway Timeout" >&2; exit 1; }
        exit 0 ;;
    esac
    echo "fake gh: unexpected call: $*" >&2
    exit 3
  SH

  module_function

  # @param bin [String] becomes a PATH entry
  # @param state [String] where the fake keeps its log, switches and remotes
  # @return [String] bin
  def install(bin, state)
    FileUtils.mkdir_p([bin, state])
    path = File.join(bin, "gh")
    File.write(path, format(SCRIPT, state:, login: LOGIN))
    File.chmod(0o755, path)
    bin
  end

  # @param state [String]
  # @return [Array<String>] each call's arguments, in order
  def calls(state)
    log = File.join(state, "argv.log")
    File.exist?(log) ? File.readlines(log, chomp: true) : []
  end
end

# A `git` for a spec to put first on PATH: it appends the arguments of every
# call to `<log>`, delegates to the real git, and hangs only for a push when
# `<hang_marker>` exists, writing its pid to `<pid_file>` first. A fake that
# slept for anything else would orphan Bundler's own `git ls-files -z`.
module LoggingGit
  module_function

  # @param bin [String] becomes a PATH entry
  # @param log [String]
  # @param hang_marker [String]
  # @param pid_file [String]
  # @return [String] bin
  def install(bin, log:, hang_marker:, pid_file:)
    FileUtils.mkdir_p(bin)
    path = File.join(bin, "git")
    File.write(path, <<~SH)
      #!/bin/sh
      echo "$@" >> '#{log}'
      if [ "$3" = push ] && [ -f '#{hang_marker}' ]; then
        echo $$ > '#{pid_file}'
        exec sleep 30
      fi
      exec #{ProfileRepository::GIT} "$@"
    SH
    File.chmod(0o755, path)
    bin
  end
end

# A scratch home, a git configuration that names Alan Turing and nothing
# else, and a fake `gh` first on PATH. Set `identity` to false for a git
# whose configuration is EMPTY (git then falls back to guessing
# `login@hostname`, which dota must refuse), and `git_extra_config` to add
# settings such as a failing hook.
RSpec.shared_context "with a fake gh" do
  let(:root) { Dir.mktmpdir("dot-agent-publish") }
  let(:home) { File.join(root, "home") }
  let(:state) { File.join(root, "gh-state") }
  let(:gh_bin) { File.join(root, "gh-bin") }
  let(:git_config) { File.join(root, "gitconfig") }
  let(:identity) { true }
  # More git configuration, appended to the global file: a hooks path, a signing program.
  let(:git_extra_config) { "" }
  # Sends every github.com address to the fake's own directory, so git cannot reach the real one either.
  let(:github_config) do
    "[url \"#{state}/remotes/\"]\n#{%w[git@github.com: https://github.com/ ssh://git@github.com/].map { "\tinsteadOf = #{it}\n" }.join}"
  end
  # The variables gh would take a token from; empty, so the developer's own never reach a spec.
  let(:tokens) { { "GH_TOKEN" => "", "GITHUB_TOKEN" => "", "GH_HOST" => "" } }
  # What git runs for ssh; it connects to nothing.
  let(:git_ssh) { "false" }
  let(:profile) { File.join(home, ".config", "dot-agent", "profile") }
  let(:remote_repository) { File.join(state, "remotes", "alan-turing", "my-dot-agent-config.git") }
  let(:world_environment) do
    { "HOME" => home, "XDG_CONFIG_HOME" => File.join(home, ".config"), "DOT_AGENT_ROOT" => File.join(root, "work"),
      "AGENTS_DIR" => File.join(home, ".agents"), "CLAUDE_DIR" => File.join(home, ".claude"),
      "CODEX_HOME" => File.join(home, ".codex"), "GIT_CONFIG_GLOBAL" => git_config, "GIT_CONFIG_NOSYSTEM" => "1",
      "GIT_TERMINAL_PROMPT" => "0", "GIT_SSH_COMMAND" => git_ssh, "PATH" => "#{gh_bin}#{File::PATH_SEPARATOR}#{ENV.fetch("PATH")}" }.merge(tokens)
  end

  around do |example|
    FileUtils.mkdir_p(home)
    FakeGh.install(gh_bin, state)
    user = identity ? "[user]\n\tname = Alan Turing\n\temail = alan.turing@manchester.edu\n" : ""
    File.write(git_config, "[init]\n\tdefaultBranch = main\n#{user}#{github_config}#{git_extra_config}")
    saved = ENV.to_h
    ENV.delete_if { |name, _| name.start_with?("GIT_AUTHOR_", "GIT_COMMITTER_") }
    ENV.update(world_environment)
    example.run
  ensure
    ENV.replace(saved)
    FileUtils.rm_rf(root)
  end
end
