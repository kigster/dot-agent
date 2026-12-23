# frozen_string_literal: true

require "rbconfig"
require_relative "../../../../support/fake_gh"
require_relative "../../checkout/profile_repository"

# The real executable, signalled by the git it runs while that git creates the
# repository: the moment the profile is half made.
RSpec.describe "dota local generate, signalled during git init" do # rubocop:disable RSpec/DescribeClass
  include_context "with a fake gh"

  let(:exe) { File.expand_path("../../../../../exe/dota", __dir__) }
  let(:stderr_file) { File.join(root, "dota.err") }
  let(:signalling_bin) { File.join(root, "signalling-bin") }
  let(:environment) { world_environment.merge("PATH" => "#{signalling_bin}#{File::PATH_SEPARATOR}#{world_environment.fetch("PATH")}") }
  let(:bare) { File.join(root, "backup.git").tap { ProfileRepository.git(root, "init", "--quiet", "--bare", it) } }
  let(:status) do
    Process.wait2(Process.spawn(environment, RbConfig.ruby, exe, "local", "generate", "-y", bare,
                                in: File::NULL, out: File::NULL, err: stderr_file)).last
  end

  %w[INT TERM HUP].each do |signal|
    describe "by #{signal}" do
      before do
        FileUtils.mkdir_p(signalling_bin)
        git = File.join(signalling_bin, "git")
        File.write(git, "#!/bin/sh\n#{ProfileRepository::GIT} \"$@\" || exit $?\ncase \"$*\" in init*dot-agent/profile*) kill -#{signal} $PPID; sleep 0.2 ;; esac\nexit 0\n")
        File.chmod(0o755, git)
      end

      it "exits 130 and leaves nothing behind", :aggregate_failures do
        expect(status.exitstatus).to eq(130)
        expect(File.read(stderr_file)).to include("dota: interrupted before anything was published; nothing is left behind")
        expect(File).not_to exist(File.join(home, ".config"))
      end
    end
  end
end
