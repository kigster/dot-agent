# frozen_string_literal: true

require "bundler/gem_tasks"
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

desc "Make every file git tracks world-readable, except secrets"
task permissions: [:clean] do
  # .env files hold decrypted secrets (see .envrc), so they keep their permissions. So does what git
  # does not track, and what a link leads to.
  tracked = IO.popen(%w[git ls-files -z], &:read).split("\0")
  files = tracked.reject { |file| file.match?(%r{(\A|/)\.env}) || File.symlink?(file) || !File.file?(file) }
  folders = files.flat_map { |file| Pathname(file).dirname.descend.to_a }.uniq | [Pathname(".")]
  files.each { |file| File.chmod(File.stat(file).mode | 0o044, file) }
  folders.each { |folder| folder.chmod(folder.stat.mode | 0o055) }
end

# bin/build-gem sets what the gem's files need, executables included, whatever
# the checkout and the umask say; every way to build the gem goes through it.
Rake::Task[:build].clear_actions.enhance([:permissions]) { shell("bin/build-gem", "pkg") }

desc "Write CHANGELOG.md from GitHub's issues and pull requests, for this version; commits nothing"
task :changelog do
  Bundler.with_unbundled_env { shell("bin/changelog", Gem::Specification.load(Dir["*.gemspec"].first).version.to_s) }
end

# Bundler's release keeps a tag that is there, even one behind the commit it
# builds. The scripts run outside the bundle, which holds no changelog generator.
Rake::Task[:release].clear
desc "Update CHANGELOG.md, build, tag, push, create the GitHub release and publish the gem; runs no specs"
task(:release) { Bundler.with_unbundled_env { exec(RbConfig.ruby, "bin/release") } }

YARD::Rake::YardocTask.new(:doc) do |t|
  t.files = %w[lib/**/*.rb exe/* - README.md LICENSE.txt]
  t.files << "CHANGELOG.md" if File.exist?("CHANGELOG.md")
  t.options.unshift("--title", Gem::Specification.load(Dir["*.gemspec"].first).summary)
  t.after = -> { exec("open doc/index.html") } if RUBY_PLATFORM.include?("darwin")
end

RSpec::Core::RakeTask.new(:spec)

task default: :spec
