# frozen_string_literal: true

require_relative "../checkout/profile_repository"

# Two machines with one profile and one upstream repository: what each
# installs when upstream moves, and when both moved the recorded commit.
RSpec.describe "dota install, dota refresh and the recorded commits", type: :aruba do
  let(:upstream) { expand_path("upstream") }
  let(:remote) { expand_path("profile.git") }
  let(:desk) { expand_path("desk") }
  let(:laptop) { expand_path("laptop") }
  let(:configuration) { "sources:\n  - name: up\n    type: skills\n    repo: #{upstream}\n" }

  before do
    ProfileRepository::ENVIRONMENT.each { |name, value| set_environment_variable(name, value) }
    FileUtils.mkdir_p(upstream)
    HermeticGit.git(upstream, "init", "--quiet", "--initial-branch", "main")
    publish("first")
    share(desk)
    on(desk, "install -y")
  end

  # @param root [String]
  # @return [String]
  def profile(root) = File.join(root, ".config/dot-agent/profile")

  # Gives a machine a profile whose origin is the remote.
  #
  # @param root [String]
  # @return [void]
  def share(root)
    install_profile(root, configuration)
    File.write(File.join(profile(root), ".gitignore"), "config/configuration.schema.json\n")
    HermeticGit.git(expand_path("."), "init", "--quiet", "--bare", "--initial-branch", "main", remote)
    HermeticGit.git(profile(root), "init", "--quiet", "--initial-branch", "main")
    HermeticGit.git(profile(root), "remote", "add", "origin", remote)
    HermeticGit.commit_all(profile(root))
    HermeticGit.git(profile(root), "push", "--quiet", "-u", "origin", "HEAD")
  end

  # @param root [String] the home of the machine
  # @param arguments [String]
  # @return [String] what it said
  def on(root, arguments)
    { "HOME" => root, "AGENTS_DIR" => File.join(root, ".agents"), "CLAUDE_DIR" => File.join(root, ".claude"),
      "DOT_AGENT_ROOT" => File.join(root, "work"), "CODEX_HOME" => File.join(root, ".codex"), "XDG_CONFIG_HOME" => File.join(root, ".config") }
      .each { |name, value| set_environment_variable(name, value) }
    run_command_and_stop("dota #{arguments}", fail_on_error: false)
    last_command_started.stderr
  end

  # @param text [String]
  # @return [String] the commit
  def publish(text)
    FileUtils.mkdir_p(File.join(upstream, "skills/tidy"))
    File.write(File.join(upstream, "skills/tidy/SKILL.md"), "---\nname: tidy\n---\n#{text}\n")
    HermeticGit.commit_all(upstream, text)
    HermeticGit.git(upstream, "rev-parse", "HEAD").chomp
  end

  # @param root [String]
  # @return [String] the last line of the installed skill
  def installed(root) = File.readlines(File.join(root, ".agents/skills/tidy/SKILL.md"), chomp: true).last

  # @param root [String]
  # @return [Array<String>] the recorded commits of the source
  def recorded(root) = File.read(File.join(profile(root), "config/source-commits.csv")).scan(/^up,[^,]*,(\h+)/).flatten

  # @param root [String]
  # @return [String]
  def status(root) = HermeticGit.git(profile(root), "status", "--porcelain")

  it "gives a new machine the recorded commit, though upstream has moved", :aggregate_failures do
    publish("second")
    on(laptop, "local clone #{remote}")
    on(laptop, "install")
    expect(installed(laptop)).to eq("first")
    expect(status(laptop)).to eq("")
  end

  it "refuses a conflict before it fetches", :aggregate_failures do
    File.write(File.join(profile(desk), "config/source-commits.csv"), "<<<<<<< HEAD\n")
    expect(on(desk, "refresh")).to include("holds a git merge conflict")
    expect(last_command_started).to have_exit_status(78)
  end

  describe "when the desk refreshed, and the laptop pulled that" do
    before do
      on(laptop, "local clone #{remote}")
      on(laptop, "install")
      publish("second")
      on(desk, "refresh")
      on(desk, "install -y")
      publish("third")
      on(laptop, "local pull")
    end

    # @param root [String]
    # @return [String] what list says of the source
    def listed(root)
      on(root, "list")
      last_command_started.stdout[/^  up .*/]
    end

    it("list says so before an install") { expect(listed(laptop)).to match(/\h{8}, recorded \h{8}: run `dota install --overwrite`\]/) }

    describe "and the laptop installs" do
      let!(:output) { on(laptop, "install") }

      it("leaves the skill as it is") { expect(installed(laptop)).to eq("first") }
      it("leaves the profile clean") { expect(status(laptop)).to eq("") }
      it("lists what is behind") { expect(listed(laptop)).to include(", 1 installed item behind it: run `dota install --overwrite`]") }

      it "says so in one line, and never names refresh", :aggregate_failures do
        expect(output.scan("1 installed skill or plugin is behind the recorded commits: `dota install --overwrite` installs those, " \
                           "and saves an edited copy under ~/.agents/.backups first").size).to eq(1)
        expect(output).not_to include("dota refresh", "file manifest lists")
      end
    end

    it "install --overwrite brings the laptop to the desk's commit, and not to the newest", :aggregate_failures do
      expect(on(laptop, "install --overwrite")).not_to include("behind")
      expect(installed(laptop)).to eq("second")
      expect(status(laptop)).to eq("")
      expect(listed(laptop)).not_to match(/behind|recorded/)
    end

    describe "and the skill was edited on the laptop" do
      let(:skill) { File.join(laptop, ".agents/skills/tidy/SKILL.md") }
      let(:saved) { Dir.glob(File.join(laptop, ".agents/.backups/skills/*/SKILL.md")).map { File.read(it) } }

      before { File.write(skill, "mine\n") }

      it "is left alone, and named with the way out, which is not refresh", :aggregate_failures do
        expect(on(laptop, "install")).to include("not what the file manifest lists: skills/tidy. `dota install --overwrite` installs the recorded commits")
        expect(last_command_started.stderr).not_to include("dota refresh")
        expect(File.read(skill)).to eq("mine\n")
      end

      it "is saved by install --overwrite" do
        on(laptop, "install --overwrite")
        expect([installed(laptop), saved]).to eq(["second", ["mine\n"]])
      end
    end
  end

  # Each moved the source while the other was not looking.
  { "has not committed that" => [], "has committed that" => ["local commit"] }.each do |state, before_the_pull|
    describe "when both refreshed, to different commits, and the laptop #{state}" do
      let!(:commits) { [] }
      let!(:said) { take_turns(before_the_pull) }

      # @param words [Array<String>] what the laptop runs before it pulls
      # @return [String] what the pull said
      def take_turns(words)
        ["local clone #{remote}", "install"].each { on(laptop, it) }
        [desk, laptop].each do |root|
          commits << publish("from #{File.basename(root)}")
          on(root, "refresh")
          sleep 1.1
        end
        ["local commit", "local push"].each { on(desk, it) }
        words.each { on(laptop, it) }
        on(laptop, "local pull")
      end

      it "is no obstacle to the pull, which keeps both rows", :aggregate_failures do
        expect(said).to include("updated your profile from origin")
        expect(last_command_started).to have_exit_status(0)
        expect(recorded(laptop)).to match_array(commits)
      end

      it "settles in one round on the one recorded last", :aggregate_failures do
        on(laptop, "install -y")
        on(desk, "local pull")
        on(desk, "install --overwrite")
        [desk, laptop].each { expect([recorded(it), installed(it), status(it)]).to eq([[commits.last], "from laptop", ""]) }
      end
    end
  end

  it "stops a pull for a line somebody wrote in the file" do
    File.write(File.join(profile(desk), "config/source-commits.csv"), "# keep up at this one\n", mode: "a")
    expect(on(desk, "local pull")).to include("changes that are not committed: config/source-commits.csv")
  end

  # A name with "token" or "auth" in it, beside something that looks random.
  describe "with a repository whose name sounds like a secret" do
    let(:upstream) { expand_path("auth-token-tools") }

    it "commits the file without a word about secrets", :aggregate_failures do
      publish("second")
      on(desk, "refresh")
      expect(on(desk, "local commit")).not_to match(/secret|API|key/i)
      expect(last_command_started).to have_exit_status(0)
    end
  end
end
