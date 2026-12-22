# frozen_string_literal: true

require "English"
require "bundler/gem_tasks"
require "open3"
require "rspec/core/rake_task"
require "yard"

# Rake ignores a task block's return value, so a failed command has to abort
# the task itself.
def shell(*args)
  command = args.join(" ")
  puts "running: #{command}"
  system(command) or abort "failed: #{command}"
end

CLEAN.include("pkg", "tmp", "coverage", "doc")

# The gem dot-agent replaces ships pr-review-labels too, and RubyGems
# refuses to replace another gem's executable without asking a terminal. --force
# answers yes. It also skips the dependency and Ruby version checks, which the
# bundle running this Rakefile has already passed.
#
# @param flags [Array<String>] extra `gem install` flags, such as --local
# @return [void]
def install_built_gem(*flags)
  spec = Gem::Specification.load(Dir["*.gemspec"].first)
  shell("gem", "install", "--force", *flags, "pkg/#{spec.full_name}.gem")
end

desc "Build the gem and install it locally"
task gem: [:build] do
  install_built_gem
end

# Bundler's install tasks keep their descriptions and their build prerequisite;
# only the command they run changes.
Rake::Task[:install].clear_actions.enhance { install_built_gem }
Rake::Task["install:local"].clear_actions.enhance { install_built_gem("--local") }

desc "Make every file world-readable before packaging, except secrets"
task permissions: [:clean] do
  # .env files hold decrypted secrets (see .envrc), so they keep their permissions.
  shell("/usr/bin/find . -path ./.git -prune -o -name '.env*' -prune -o " \
        "-type d -exec chmod o+rx,g+rx {} + -o -type f -exec chmod o+r,g+r {} +")
end

# bin/build-gem sets what the gem's files need, executables included, whatever
# the checkout and the umask say; every way to build the gem goes through it.
Rake::Task[:build].clear_actions.enhance([:permissions]) { shell("bin/build-gem", "pkg") }

# GitHub answers 60 questions an hour without a token, which is too few. The
# token goes to the generator in its environment, where no process list or
# printed command shows it.
#
# @return [Hash{String => String}] CHANGELOG_GITHUB_TOKEN as it is set, or the one gh is signed in with
def changelog_token
  return {} if ENV["CHANGELOG_GITHUB_TOKEN"]

  token, _err, status = Open3.capture3("gh", "auth", "token")
  status.success? ? { "CHANGELOG_GITHUB_TOKEN" => token.strip } : {}
rescue Errno::ENOENT
  {}
end

desc "Write CHANGELOG.md from GitHub's issues and pull requests, this version as the next release; commits nothing"
task :changelog do
  version = Gem::Specification.load(Dir["*.gemspec"].first).version
  command = %W[github_changelog_generator --user kigster --project dot-agent --future-release v#{version}]
  puts "running: #{command.join(" ")}"
  # Outside the bundle, which does not hold the generator. 127 is a version manager's shim without the gem.
  done = Bundler.with_unbundled_env { system(changelog_token, *command) }
  abort "github_changelog_generator is not installed; run: gem install github_changelog_generator" if done.nil? || $CHILD_STATUS.exitstatus == 127
  abort "failed: #{command.join(" ")}" unless done
end

YARD::Rake::YardocTask.new(:doc) do |t|
  t.files = %w[lib/**/*.rb exe/* - README.md LICENSE.txt]
  t.files << "CHANGELOG.md" if File.exist?("CHANGELOG.md")
  t.options.unshift("--title", Gem::Specification.load(Dir["*.gemspec"].first).summary)
  t.after = -> { exec("open doc/index.html") } if RUBY_PLATFORM.include?("darwin")
end

RSpec::Core::RakeTask.new(:spec)

task default: :spec
