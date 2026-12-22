# frozen_string_literal: true

require "fileutils"
require "simplecov"
require "coverage/badge"

# The badge belongs to the repository root, the one docs/badges the README
# reads, wherever the suite is started from.
#
# The directory is made up front because the move happens in `at_exit`, and
# without it the whole suite dies there, which reports as a passing run
# followed by a stack trace.
REPO_ROOT = File.expand_path("..", __dir__)
BADGE_DIR = File.join(REPO_ROOT, "docs", "badges")
FileUtils.mkdir_p(BADGE_DIR)

SimpleCov.start do
  # `cover` is what makes the number mean anything: without it SimpleCov only
  # counts files some example happened to load, so a library nobody requires
  # reports 100% of nothing. With it, an untested file counts as 0% and the
  # report is restricted to this pattern, which is also why `spec/` and `bin/`
  # need no separate exclusion.
  cover "lib/**/*.rb"

  # The floor applies to a whole-suite run only (`just test-coverage`, CI):
  # a run of one spec file loads a fraction of lib/ and would always fail it.
  minimum_coverage 95 if ENV["COVERAGE"]
  enable_coverage :branch

  self.formatters = [
    SimpleCov::Formatter::HTMLFormatter,
    Coverage::Badge::Formatter
  ]
end

# The suite swaps $stderr for a StringIO below; SimpleCov reports a missed
# minimum on $stderr, so the real one is put back before it speaks.
REAL_STDERR = $stderr

SimpleCov.at_exit do
  $stderr = REAL_STDERR
  SimpleCov.result.format!
  puts "Coverage: #{SimpleCov.result.covered_percent.round(2)}%" # rubocop:disable RSpec/Output
  # The tracked badge describes the whole suite; a partial run must not rewrite it.
  FileUtils.mv("coverage/badge.svg", File.join(BADGE_DIR, "coverage_badge.svg")) if ENV["COVERAGE"]
end

require "tmpdir"

# Colour is decided by `$stderr.tty?`, which is FALSE under CI (piped) and TRUE
# in a developer's terminal. Left alone, that makes the suite environment-
# dependent: assertions on rendered text see bare strings in CI and ANSI escape
# sequences locally, so a green CI run says nothing about a local one.
#
# Forcing it off makes every content assertion test content. The coloured path
# is still covered, deliberately, by examples that stub `UI.color?`, rather
# than by accident, differently, on each machine.
ENV["NO_COLOR"] = "1"

# A second layer under `HermeticGit`: whatever git a spec starts, even one that
# bypasses the helper, ignores the developer's global and system configuration
# (signing keys, hooks, `insteadOf` rewrites). An example that needs an identity
# sets its own through the helper.
ENV["GIT_CONFIG_GLOBAL"] ||= File::NULL
ENV["GIT_CONFIG_NOSYSTEM"] = "1"

require "stringio"

$stderr = StringIO.new

require_relative "support/captured_stream"
require_relative "support/hermetic_git"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "dot/agent"
require "rspec/its"
require_relative "support/aruba"
require_relative "support/install_home"
require_relative "support/fake_rubygems"
require_relative "support/hooks_profile"
require_relative "support/agents_home"

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!
  config.expect_with :rspec do |c|
    c.syntax = :expect
  end
  config.mock_with(:rspec) { |m| m.verify_partial_doubles = true }
  config.filter_run_when_matching :focus
  config.order = :random
  Kernel.srand config.seed
end
