# frozen_string_literal: true

require "aruba/rspec"

# In-process: the suite builds a Launcher per example instead of forking, so
# the CLI's own code counts towards coverage and an example costs
# milliseconds rather than a Ruby boot.
Aruba.configure do |config|
  config.command_launcher = :in_process
  config.main_class = Dot::Agent::Launcher
end

# A marked profile under each example's isolated home.
module ProfileFixture
  def install_profile(home, config)
    root = File.join(home, ".config", "dot-agent", "profile")
    FileUtils.mkdir_p([File.join(root, "config"), File.join(root, "context")])
    File.write(File.join(root, ".dot-agent.yml"), "schema_version: 1\ntype: personal-profile\n")
    File.write(File.join(root, "config", "configuration.yml"), config)
  end
end

RSpec.configure { it.include ProfileFixture, type: :aruba }
