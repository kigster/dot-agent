# frozen_string_literal: true

# rugged is installed when it is missing, but never by a dry run, however the
# flag is typed.
RSpec.describe "the flags of a dry run", type: :aruba do
  before { set_environment_variable("HOME", expand_path("home")) }

  { "-n" => false, "--dry-run" => false, "-nv" => false, "-vn" => false, "--dry" => false, "" => true, "-v" => true }.each do |flags, allowed|
    it "#{allowed ? "allows" : "forbids"} installing rugged with #{flags.empty? ? "none" : flags}" do
      run_command_and_stop("dota local push #{flags}", fail_on_error: false)
      expect(Dot::Agent::Libgit.install).to be(allowed)
    end
  end
end
