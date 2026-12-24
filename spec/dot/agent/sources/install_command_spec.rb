# frozen_string_literal: true

require_relative "sandbox"

# A `type: command` source.
#
# `npx skills add …` and friends install a skill without a repository to
# clone. Running the command inside `.sources/<name>` rather than letting it
# write to ~/.claude/skills is what keeps its output inside the manifest, the
# filters and the prune that every other source type relies on.
RSpec.describe Dot::Agent::Sources, "#install" do
  subject(:sources) { described_class.new(paths:, reporter:, runner:) }

  include_context "with a sources sandbox"

  let(:tally) { File.join(tmp, "runs") }
  let(:command) { installer(skills: %w[alpha beta], tally:) }
  let(:source) { { "name" => "cmd", "type" => "command", "install" => command } }
  let(:config) { { "sources" => [source] } }
  let(:runs) { File.read(tally).size }

  describe "a first install" do
    before { sources.install }

    it("installs the skills the command wrote") { expect(installed_skills).to eq(%w[alpha beta]) }
    it("runs it inside staging") { expect(File.directory?(File.join(paths.staging, "cmd", ".claude", "skills", "alpha"))).to be(true) }

    describe "when the command writes bundles" do
      let(:command) { installer(plugins: %w[quota]) }

      it { expect(installed_plugins).to eq(%w[quota]) }
      it("fans their skills out") { expect(installed_skills).to eq(%w[quota-skill]) }
      it { expect(File).to exist(File.join(paths.plugins, "quota", "plugin.json")) }
    end

    # `npx skills add` writes .claude/; Braintrust's `bt setup skills` writes
    # .agents/ even when told --agent claude. Both are real, so both are
    # looked for.
    describe "when the command writes under .agents" do
      let(:command) { installer(skills: %w[alpha], root: ".agents") }

      it { expect(installed_skills).to eq(%w[alpha]) }
    end

    describe "when the command fails" do
      let(:command) { installer(fail_with: 3) }

      it { expect(output).to include("exited 3").and include("the registry said no") }
      it { expect(installed_skills).to be_empty }
    end

    describe "when the command is not on PATH" do
      let(:command) { "definitely-not-a-command --yes" }

      it("says so rather than dying") { expect(output).to include("definitely-not-a-command is not on PATH") }
    end

    describe "when the command writes nothing" do
      let(:command) { "true" }

      it { expect(output).to include("the command wrote nothing to .sources/cmd/.claude") }
    end

    describe "when it takes filters" do
      let(:command) { installer(skills: %w[alpha beta gamma]) }
      let(:source) { super().merge("include_skills" => "/\\A(alpha|gamma)\\z/") }

      it { expect(installed_skills).to eq(%w[alpha gamma]) }
    end
  end

  # npx re-downloads its package every time, and an install is run several
  # times a day.
  # Issue #60: output the command wrote before failing is never taken for a
  # finished install, so the next run tries again.
  describe "a command that writes part of a skill and then fails" do
    let(:command) do
      File.join(tmp, "half").tap do |script|
        File.write(script, "#!/bin/sh\nprintf x >> #{tally.shellescape}\n#{skill_line(".claude/skills/alpha")}\nexit 4\n")
        File.chmod(0o755, script)
      end
    end

    before { sources.install }

    it "publishes nothing to staging, leaves no scratch", :aggregate_failures do
      expect(installed_skills).to be_empty
      expect(File).not_to exist(File.join(paths.staging, "cmd"))
      expect(Dir.children(paths.staging).grep(/\A\.fetch-/)).to be_empty
    end

    describe "and the next run" do
      before { sources.install }

      it("runs it again") { expect(runs).to eq(2) }
    end

    describe "and the next run, once the command works" do
      before do
        write_yaml(local_config, "sources" => [source.merge("install" => installer(name: "fixed", skills: %w[alpha], tally:))])
        sources.install
      end

      it "checks the installed skills, runs", :aggregate_failures do
        expect(installed_skills).to eq(%w[alpha])
        expect(runs).to eq(2)
      end
    end
  end

  # A first run that succeeded but wrote nothing leaves an empty directory,
  # which is not a run that counts. Every later run is still a run, so it too
  # goes through scratch: a failure halfway never reads as installed.
  describe "a command that writes nothing, then fails halfway on every later run" do
    let(:command) do
      File.join(tmp, "toggle").tap do |script|
        File.write(script, <<~SH)
          #!/bin/sh
          printf x >> #{tally.shellescape}
          [ "$(wc -c < #{tally.shellescape})" -le 1 ] && exit 0
          #{skill_line(".claude/skills/p")}
          exit 1
        SH
        File.chmod(0o755, script)
      end
    end

    before { 3.times { sources.install } }

    it "runs it every time", :aggregate_failures do
      expect(installed_skills).to be_empty
      expect(runs).to eq(3)
      expect(output).not_to include("already installed")
      expect(File).not_to exist(File.join(paths.staging, "cmd", ".claude", "skills", "p"))
    end
  end

  describe "a second install" do
    before { 2.times { sources.install } }

    it "leaves the command alone", :aggregate_failures do
      expect(runs).to eq(1)
      expect(installed_skills).to eq(%w[alpha beta])
      expect(output).to include("cmd: already installed")
    end
  end

  describe "an install under --refetch, which fetches every source again" do
    before do
      sources.install
      sources.install(refetch: true)
    end

    it("runs it again") { expect(runs).to eq(2) }
  end

  describe "a dry run" do
    before { sources.install(dry_run: true) }

    it("names the command rather than running it") { expect(output).to include("cmd: $ #{command}") }
    it { expect(File.exist?(tally)).to be(false) }
    it { expect(output).to include("would install whatever the command writes into .sources/cmd/.claude") }
  end

  # The whole reason the command runs inside .sources: what it wrote is an
  # ordinary source tree, so tightening a filter takes a skill back.
  describe "tightening a filter after the fact" do
    before do
      sources.install
      write_yaml(local_config, "sources" => [source.merge("exclude_skills" => "/\\Abeta\\z/")])
      sources.install
    end

    it { expect(installed_skills).to eq(%w[alpha]) }
  end

  # One command can write a bundle and some loose skills at once, and wanting
  # only one half of that is a normal thing to want.
  describe "adopt" do
    let(:command) { installer(skills: %w[alpha], plugins: %w[quota]) }

    before { sources.install }

    describe "when it is left out" do
      it { expect(installed_plugins).to eq(%w[quota]) }
      it { expect(installed_skills).to eq(%w[alpha quota-skill]) }
    end

    describe "when it takes the skills" do
      let(:source) { super().merge("adopt" => ["skills"]) }

      it { expect(installed_plugins).to be_empty }
      it { expect(installed_skills).to eq(%w[alpha]) }
    end

    describe "when it takes the bundle" do
      let(:source) { super().merge("adopt" => ["plugins"]) }

      it { expect(installed_plugins).to eq(%w[quota]) }
      it("leaves the skills, the bundle's own included") { expect(installed_skills).to be_empty }
    end
  end

  describe "include_plugins and exclude_plugins" do
    let(:command) { installer(plugins: %w[quota ledger tax]) }

    before { sources.install }

    describe "when include_plugins names one" do
      let(:source) { super().merge("include_plugins" => "/\\Aquota\\z/") }

      it { expect(installed_plugins).to eq(%w[quota]) }
    end

    describe "when exclude_plugins names one" do
      let(:source) { super().merge("exclude_plugins" => "/\\Aquota\\z/") }

      it { expect(installed_plugins).to eq(%w[ledger tax]) }
      it("skips the skills of a bundle it did not install") { expect(installed_skills).to eq(%w[ledger-skill tax-skill]) }
      it { expect(output).to include("exclude_plugins /\\Aquota\\z/ skipped plugins/quota") }
    end

    describe "when both are set" do
      let(:source) { super().merge("include_plugins" => "/.*/", "exclude_plugins" => "/\\Aledger\\z/") }

      it("applies them in the order written") { expect(installed_plugins).to eq(%w[quota tax]) }
    end
  end

  describe "--no-executables" do
    describe "when the command never ran" do
      before { sources.install(executables: false) }

      it { expect(output).to include("cmd: --no-executables, not running") }
      it { expect(File.exist?(tally)).to be(false) }
    end

    describe "when its output is gone" do
      before do
        sources.install
        FileUtils.rm_rf(File.join(paths.staging, "cmd"))
        sources.install(executables: false)
      end

      it("does not run it") { expect(runs).to eq(1) }
      it("keeps what it installed before") { expect(installed_skills).to eq(%w[alpha beta]) }
    end

    describe "when its output is still there" do
      before do
        sources.install
        sources.install(executables: false)
      end

      it("installs from it") { expect(installed_skills).to eq(%w[alpha beta]) }
    end

    describe "when --refetch fetches again" do
      before do
        sources.install
        sources.install(refetch: true, executables: false)
      end

      it("keeps the command's output") { expect(installed_skills).to eq(%w[alpha beta]) }
      it { expect(runs).to eq(1) }
    end

    describe "when --refetch fetches again, and the next run has executables again" do
      before do
        sources.install
        sources.install(refetch: true, executables: false)
        sources.install
      end

      it("still does not run it") { expect(runs).to eq(1) }
    end
  end

  # An installer told to configure "the current repo" walks up for a .git,
  # and from inside .sources/<name> the first one it meets is the tree being
  # installed into. Staging is a repository of its own so the walk stops where
  # the containment does.
  describe "an installer that writes at the git root it finds" do
    let(:command) { installer(skills: %w[alpha], at_git_root: true) }

    before do
      FileUtils.mkdir_p(paths.work)
      git(paths.work, "init", "-q", "-b", "main")
      sources.install
    end

    it { expect(installed_skills).to eq(%w[alpha]) }
    it { expect(File.directory?(File.join(paths.staging, "cmd", ".claude", "skills", "alpha"))).to be(true) }
    it("leaves the tree above alone") { expect(File.exist?(File.join(paths.work, ".claude"))).to be(false) }
  end

  # Without a repository of its own around it, the command could write into
  # the one the work directory sits in, so it does not run.
  describe "when git cannot make staging a repository" do
    let(:runner) do
      Class.new(Dot::Agent::Sources::Runner) do
        def capture(*argv, **) = argv.include?("init") ? super(*argv, "--no-such-option", **) : super
      end.new(out: log)
    end

    before { sources.install }

    it("runs no command") { expect(File).not_to exist(tally) }
    it { expect(output).to include("cmd: git init failed: error: unknown option") }
    it { expect { sources.complete!("install") }.to raise_error(Dot::Agent::Sources::Incomplete, /sources: cmd/) }
  end

  describe "when git is not installed" do
    let(:runner) do
      Class.new(Dot::Agent::Sources::Runner) do
        def capture(*argv, **) = argv.first == "git" ? raise(Errno::ENOENT, "git") : super
      end.new(out: log)
    end
    let(:config) { { "sources" => [source, { "name" => "up", "type" => "skills", "repo" => upstream(%w[gamma]) }] } }

    before { sources.install }

    it { expect(output).to include("cmd: git is not on PATH", "up: git is not on PATH") }
  end
end
