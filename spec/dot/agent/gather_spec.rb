# frozen_string_literal: true

require_relative "gather/gathering_home"

RSpec::Matchers.define_negated_matcher(:not_include, :include)

# Somebody's skills from before dota, copied into a real profile repository.
RSpec.describe Dot::Agent::Gather do
  include_context "with a gathering home"

  # With a skill of yours in ~/.claude/skills, `install` links each one of
  # ~/.agents/skills into it, whoever put it there.
  describe "a skill of yours in ~/.agents that dota linked for Claude" do
    before do
      skill(".claude/skills/by-hand")
      skill(".agents/skills/mine")
      install_with_dota("enigma")
      gather
    end

    it("is linked by dota") { expect(Dot::Agent::InstallRecord.load(paths).installed?(at(".claude/skills/mine"))).to be(true) }
    it("is yours, and copied") { expect(Dir.glob("src/vendor/skills/*/*", base: profile).map { File.basename(it) }).to contain_exactly("by-hand", "mine") }
    it("leaves out only what dota installed") { expect(output).to include("1 installed by dota, passed over") }
  end

  describe "a home full of skills" do
    before do
      install_with_dota("tidy")
      link(".codex/skills/tidy", "../../.agents/skills/tidy")
      skill(".agents/skills/shared")
      link(".claude/skills", "../.agents/skills") unless File.exist?(at(".claude/skills"))
      link(".codex/skills/shared", "../../.agents/skills/shared")
      skill(".codex/skills/category/deep")
      file(".codex/skills/category/deep/scripts/run.sh", "run\n")
      File.chmod(0o755, at(".codex/skills/category/deep/scripts/run.sh"))
      skill(".codex/skills/.system/skill-creator")
      bundle(".grok/plugins/tools", author: { name: "Alan Turing, Ltd." })
      bundle(".claude/plugins/cache/market/demo/1.0.0")
      skill(".claude/plugins/cache/market/demo/1.0.0/skills/from-market")
      link(".codex/skills/from-market", "../../.claude/plugins/cache/market/demo/1.0.0/skills/from-market")
      file(".pi/agent/extensions/mine.ts", "export default 1\n")
    end

    it "copies what the user added, once each, by vendor" do
      gather
      expect(vendored).to eq(%w[plugins/alan-turing-ltd/tools/.claude-plugin/plugin.json skills/agents/shared/SKILL.md
                                skills/codex/deep/SKILL.md skills/codex/deep/scripts/run.sh])
    end

    it "copies real files, with their modes" do
      gather
      expect(File.stat(File.join(profile, "src/vendor/skills/codex/deep/scripts/run.sh")).mode & 0o777).to eq(0o755)
    end

    it("changes nothing outside the profile") { expect { gather }.not_to(change { snapshot.reject { |path, _| path.start_with?(".config/") } }) }
    it("leaves no inventory behind") { expect { gather }.not_to(change { Dir.glob(File.join(Dir.tmpdir, "dota-gather-*")) }) }

    it "adds a source for all the skills and one for each vendor's plugins" do
      gather
      expect(sources).to eq([{ "name" => "vendor-skills", "type" => "skills", "local" => "src/vendor/skills" },
                             { "name" => "vendor-plugins-alan-turing-ltd", "type" => "plugins", "local" => "src/vendor/plugins/alan-turing-ltd" }])
    end

    it "says what it passed over, and why" do
      gather
      expect(output).to include("1 installed by dota, passed over", "~/.codex/skills/from-market not taken: it belongs to an agent",
                                "~/.pi/agent/extensions/mine.ts not taken: it is a plugin for one agent only")
    end

    it "makes `install` able to install everything" do
      gather
      Dot::Agent::Sources.new(paths:, reporter:).install
      expect(Dir.children(paths.skills) + Dir.children(paths.plugins)).to include("shared", "deep", "tools")
    end

    it "does nothing the second time" do
      gather
      expect { described_class.new(paths:, reporter:, prompt:).call }.not_to(change { snapshot })
    end

    context "with a dry run" do
      let(:options) { { dry_run: true } }

      it("changes nothing") { expect { gather }.not_to(change { snapshot(root) }) }

      it "says what it would do" do
        gather
        expect(output).to include("~/.agents/skills/shared would be copied to src/vendor/skills/agents/shared",
                                  "vendor-skills, vendor-plugins-alan-turing-ltd would be added")
      end
    end

    context "with --except" do
      let(:options) { { except: ["~/.codex/skills", at(".grok")] } }

      it("leaves those directories out") { expect { gather }.to change { snapshot(File.join(profile, "src/vendor")).keys }.to(%w[skills/agents/shared/SKILL.md]) }
    end

    context "with --except for a real folder that is reached by links" do
      let(:options) { { except: [at(".agents/skills/shared")] } }

      it("leaves it out by every path") { expect { gather }.not_to(change { Dir.exist?(File.join(profile, "src/vendor/skills/agents")) }) }
    end

    context "with --except for a directory that is not there" do
      let(:options) { { except: ["~/.codxe"] } }

      it("refuses before anything") { expect(attempt).to be_a(Dot::Agent::UsageError).and(have_attributes(message: %r{no directory ~/\.codxe})) }
    end

    context "with --skills and no name" do
      let(:options) { { skills: [] } }

      it("refuses") { expect(attempt).to be_a(Dot::Agent::UsageError) }
    end

    context "with --skills" do
      let(:options) { { skills: %w[deep tidy nowhere] } }

      let!(:error) { attempt }

      it("takes only those") { expect(vendored).to eq(%w[skills/codex/deep/SKILL.md skills/codex/deep/scripts/run.sh]) }
      it("says what became of the others") { expect(output).to include("tidy: installed by dota already", "nowhere: no skill of that name found") }
      it("does not succeed") { expect(error).to have_attributes(message: /tidy, nowhere/, exit_code: 1) }
    end
  end

  describe "vendors" do
    it "takes the owner of the repository a skill is a checkout of" do
      skill("src/pack/tidy")
      checkout("src/pack", "git@github.com:Ada-Lovelace/pack.git")
      link(".claude/skills/tidy", "../../src/pack/tidy")
      gather
      expect(vendored).to eq(%w[skills/ada-lovelace/tidy/SKILL.md])
    end

    it "leaves the repository's .git out" do
      skill(".claude/skills/tidy")
      checkout(".claude/skills/tidy", "https://token@github.com/ada/tidy")
      gather
      expect(vendored).to eq(%w[skills/ada/tidy/SKILL.md])
    end

    it "does not ask the repository around a .git that git does not accept" do
      skill("src/pack/tidy")
      checkout("src", "https://github.com/ada/everything")
      FileUtils.mkdir_p(at("src/pack/.git")) && link(".claude/skills/tidy", "../../src/pack/tidy")
      gather
      expect(vendored).to eq(%w[skills/claude/tidy/SKILL.md])
    end

    it "does not take the owner of a home directory kept in git" do
      checkout(".", "https://github.com/ada/dotfiles")
      skill(".claude/skills/tidy")
      gather
      expect(vendored).to eq(%w[skills/claude/tidy/SKILL.md])
    end

    it "is not misled by GIT_DIR" do
      skill(".claude/skills/tidy")
      checkout(".claude/skills/tidy", "https://github.com/ada/tidy")
      ENV["GIT_DIR"] = File.join(profile, ".git") # the hermetic context restores it
      gather
      expect(vendored).to eq(%w[skills/ada/tidy/SKILL.md])
    end

    it "reads the lock file of npx skills" do
      skill(".agents/skills/pdf")
      file(".agents/.skill-lock.json", JSON.generate(version: 3, skills: { pdf: { source: "acme/skills", sourceType: "github" } }))
      gather
      expect(vendored).to eq(%w[skills/acme/pdf/SKILL.md])
    end

    ["not json", "[]", '{"skills":[]}', '{"skills":{"pdf":"x"}}', '{"skills":{"pdf":{"source":"../../../etc"}}}'].each do |lock|
      it "falls back to the folder for the lock #{lock}" do
        skill(".agents/skills/pdf")
        file(".agents/.skill-lock.json", lock)
        gather
        expect(vendored).to eq(%w[skills/agents/pdf/SKILL.md])
      end
    end

    { { repository: "https://github.com/acme/x" } => "acme", { repository: { url: "git+https://nowhere" }, author: "Ada" } => "ada",
      { author: "../../.." } => "grok", { author: { name: "..Sneaky/../x" } } => "sneaky-..-x" }.each do |manifest, vendor|
      it "takes #{vendor} from the manifest #{manifest}" do
        bundle(".grok/plugins/tools", **manifest)
        gather
        expect(Dir.children(File.join(profile, "src/vendor/plugins"))).to eq([vendor])
      end
    end
  end

  describe "what the profile already has" do
    before { skill(".claude/skills/blah", "old") }

    it "keeps a skill of that name anywhere in src/" do
      skill(".config/dot-agent/profile/src/skills/blah", "mine")
      gather
      expect([vendored, output]).to match([[], %r{your profile has a different one at ~/.config/dot-agent/profile/src/skills/blah}])
    end

    it "keeps an earlier copy" do
      skill(".config/dot-agent/profile/src/vendor/skills/somebody/blah", "mine")
      expect { gather }.not_to(change { snapshot(File.join(profile, "src")) })
    end

    it "does not take a SKILL.md inside another skill, or a plugin's, for one of that name" do
      skill(".config/dot-agent/profile/src/skills/big")
      skill(".config/dot-agent/profile/src/skills/big/examples/blah", "inner")
      skill(".config/dot-agent/profile/src/plugins/pack/skills/blah", "plugin's")
      gather
      expect(vendored).to eq(%w[skills/claude/blah/SKILL.md])
    end

    it "completes a run that stopped before the configuration was written" do
      skill(".config/dot-agent/profile/src/vendor/skills/claude/blah", "old")
      gather
      expect([sources.map { it["name"] }, output]).to match([%w[vendor-skills], /blah is already in your profile/])
    end
  end

  describe "a ~/.claude kept with the dotfiles, with dota's skills in it" do
    { "before the install" => %i[move install], "after it" => %i[install move] }.each do |time, steps|
      it "gives its own skill and none of dota's, when it was moved #{time}" do
        skill(".claude/skills/mine")
        move = -> { File.rename(at(".claude"), at("dotfiles")) && link(".claude", "dotfiles") }
        steps.each { it == :move ? move.call : install_with_dota("tidy") }
        gather
        expect(vendored).to eq(%w[skills/claude/mine/SKILL.md])
      end
    end
  end

  describe "links to what is not somebody's own" do
    it "passes over the profile's" do
      skill(".config/dot-agent/profile/src/skills/mine")
      link(".codex/skills/mine", File.join(profile, "src/skills/mine"))
      gather
      expect(output).to include("~/.codex/skills/mine not taken: it is in your profile")
    end

    it "passes over what dota assembled" do
      skill(".local/share/dot-agent/.sources/up/x")
      link(".codex/skills/x", at(".local/share/dot-agent/.sources/up/x"))
      gather
      expect([vendored, output]).to match([[], /dota assembled it/])
    end

    it "takes a plugin's skill with the plugin, not again by itself" do
      bundle(".grok/plugins/tools", author: "Ada")
      skill(".grok/plugins/tools/skills/inner")
      link(".codex/skills/inner", "../../.grok/plugins/tools/skills/inner")
      gather
      expect([vendored.grep(%r{\Askills/}), output]).to match([[], /inner not taken: it is part of a plugin/])
    end
  end

  describe "what cannot be gathered" do
    before { skill(".claude/skills/fine") }

    it "refuses a skill that links outside itself" do
      skill(".claude/skills/leaky")
      file(".ssh/id_rsa", "private")
      link(".claude/skills/leaky/keys", "../../../.ssh")
      expect([attempt, vendored]).to match([have_attributes(message: /leaky/), %w[skills/claude/fine/SKILL.md]])
    end

    it "says so as well when it was asked for by name" do
      skill(".codex/skills/leaky")
      link(".codex/skills/leaky/keys", "/etc")
      expect { described_class.new(paths:, reporter:, prompt:).call(skills: %w[leaky]) }.to raise_error(Dot::Agent::Gather::Incomplete, /leaky/)
    end

    it "keeps no copy of something that changed while it was copied" do
      allow(Dot::Agent::Copier::Tree).to receive(:copy).and_wrap_original do |copy, from, to|
        copy.call(from, to)
        File.write(File.join(to, "SKILL.md"), "half")
      end
      expect([attempt&.message, vendored]).to match([/changed while it was being copied/, []])
    end

    it "prints no control characters from a name" do
      skill(".claude/skills/bad\nname\e[2J")
      expect([attempt.message, output]).to all(include('bad\nname\e[2J').and(not_include("\e[2J")))
    end

    it "refuses a folder that holds dota's own" do
      file("SKILL.md", "---\nname: home\n---\n")
      link(".codex/skills/home", "../..")
      expect([attempt, output]).to match([an_instance_of(Dot::Agent::Gather::Incomplete), /your home, an agent's folder or dota's own is in it/])
    end

    it "refuses a name that is no path" do
      skill(".claude/skills/back\\slash")
      expect([attempt, output]).to match([an_instance_of(Dot::Agent::Gather::Incomplete), /cannot be used in a path/])
    end

    it "refuses to write through a link in the profile" do
      link(".config/dot-agent/profile/src", root)
      expect([attempt, Dir.children(root)]).to match([an_instance_of(Dot::Agent::ConfigError), %w[home]])
    end

    it "resolves links that stay inside the skill" do
      file(".claude/skills/fine/a.md", "a")
      link(".claude/skills/fine/b.md", "a.md")
      gather
      expect(File.symlink?(File.join(profile, "src/vendor/skills/claude/fine/b.md"))).to be(false)
    end
  end

  describe "odd but harmless content" do
    it "takes a plugin that has only empty folders" do
      FileUtils.mkdir_p(at(".grok/plugins/empty/skills"))
      gather
      expect(Dir).to exist(File.join(profile, "src/vendor/plugins/grok/empty/skills"))
    end

    ["---\nname: [\n---\n", "---\n- a\n---\n", "---\nversion: {a: 1}\nmetadata: x\n---\n", "\xFF\xFE", ""].each do |text|
      it "takes a skill whose SKILL.md is #{text.inspect}" do
        file(".claude/skills/odd/SKILL.md", text)
        gather
        expect(File.binread(File.join(profile, "src/vendor/skills/claude/odd/SKILL.md"))).to eq(text.b)
      end
    end

    it "takes a skill with a name outside ASCII" do
      skill(".claude/skills/café")
      gather
      expect(Dir.children(File.join(profile, "src/vendor/skills/claude")).map(&:unicode_normalize)).to eq(%w[café])
    end
  end

  describe "secrets" do
    let(:prompt) { answering }

    before do
      skill(".claude/skills/fine")
      file(".claude/skills/fine/config.rb", "api_key = 'k3yk3yk3yk3y'\n")
      file(".claude/skills/fine/.env", "A=1\n")
      gather
    end

    it("names the file and the line, not the secret") { expect(output).to include("src/vendor/skills/claude/fine/config.rb:1 looks like it holds a password").and(not_include("k3yk3y")) }
    it("says what git will not take along") { expect(output).to include("git ignores src/vendor/skills/claude/fine/.env,") }
    it("does not offer to commit them") { expect(prompt).not_to have_received(:yes?) }
    it("says how to go on") { expect(output).to include("`dota local commit` commits everything in your profile") }

    it "does not offer it the second time either" do
      described_class.new(paths:, reporter:, prompt:).call
      expect(prompt).not_to have_received(:yes?)
      expect(output.scan("config.rb:1 looks like").size).to eq(2)
    end

    it "does not offer it with something new" do
      skill(".claude/skills/later")
      described_class.new(paths:, reporter:, prompt:).call
      expect(prompt).not_to have_received(:yes?)
    end

    it "offers the rest once somebody has committed it on purpose" do
      HermeticGit.commit_all(profile)
      skill(".claude/skills/later")
      described_class.new(paths:, reporter:, prompt:).call
      expect(prompt).to have_received(:yes?).once
    end
  end

  describe "a secret in the configuration" do
    let(:prompt) { answering }
    let(:configuration) { "agents: []\nsources:\n  - name: tools\n    type: skills\n    repo: https://ada:s3cret@example.com/ada/tools\n" }

    it "counts, since the commit holds the configuration" do
      skill(".claude/skills/fine")
      gather
      expect(prompt).not_to have_received(:yes?)
      expect(output).to include("config/configuration.yml:5 looks like it holds a password in an address")
    end
  end

  describe "secrets where nothing is committed" do
    before { file(".claude/skills/fine/SKILL.md", "password: \"k3yk3yk3yk3y\"\n") }

    it "names them in a dry run" do
      described_class.new(paths:, reporter:, prompt: nil).call(dry_run: true)
      expect(output).to include("~/.claude/skills/fine/SKILL.md:1 looks like")
    end

    it "does not look in a skill's own .git, which is not copied" do
      file(".claude/skills/fine/.git/config", "url = https://ada:s3cret@example.com/x\n")
      described_class.new(paths:, reporter:, prompt: nil).call(dry_run: true)
      expect(output).not_to include(".git/config")
    end

    it "names them in a profile that is no repository" do
      FileUtils.rm_rf(File.join(profile, ".git"))
      gather
      expect(output).to include("src/vendor/skills/claude/fine/SKILL.md:1 looks like")
    end
  end

  describe "a skill full of files git ignores" do
    before do
      skill(".claude/skills/fine")
      file(".claude/skills/fine/.gitignore", "node_modules\n*.log\n")
      30.times { file(".claude/skills/fine/node_modules/#{it}.js") }
      30.times { file(".claude/skills/fine/#{it}.log") }
      gather
    end

    it("names an ignored folder once") { expect(output.scan("node_modules")).to eq(%w[node_modules]) }
    it("counts what is too much to list") { expect(output).to include("... and 11 more") }
  end

  describe "the offer to commit" do
    let(:prompt) { instance_double(TTY::Prompt, yes?: true) }
    let(:committed) { HermeticGit.git(profile, "show", "--name-only", "--format=").split("\n") }

    before do
      skill(".claude/skills/fine[1]")
      file(".config/dot-agent/profile/context/draft.md", "not ready\n")
      HermeticGit.git(profile, "add", "context/draft.md")
    end

    it "commits what was gathered and the configuration, and nothing else" do
      gather
      expect(committed).to contain_exactly("src/vendor/skills/claude/fine[1]/SKILL.md", "config/configuration.yml")
    end

    it "leaves what was staged before as it was" do
      gather
      expect(HermeticGit.git(profile, "status", "--porcelain")).to eq("A  context/draft.md\n")
    end

    it "is made again for copies an earlier run left uncommitted" do
      described_class.new(paths:, reporter:, prompt: nil).call
      gather
      expect(committed).to include("src/vendor/skills/claude/fine[1]/SKILL.md", "config/configuration.yml")
    end

    it "is not made when nothing was gathered" do
      File.write(paths.config_file, "# under way\n#{configuration}")
      described_class.new(paths:, reporter:, prompt: nil).call(except: [at(".claude")])
      expect(output).not_to include("not committed")
    end

    it "prints the commands for those paths without a terminal" do
      described_class.new(paths:, reporter:, prompt: nil).call
      expect(output).to include("add -- src/vendor/skills/claude/fine\\[1\\] config/configuration.yml && git -C")
    end

    it "does not undo the gathering when git cannot commit" do
      File.write(File.join(profile, ".git/index.lock"), "")
      expect([attempt&.message, vendored.size]).to match([/\Agathering finished, but/, 1])
    end
  end

  describe "what this user may not read" do
    before do
      skill(".claude/skills/fine")
      closed.each { File.chmod(0, it) }
    end

    after { closed.each { File.chmod(0o700, it) } }

    context "when it is a folder" do
      let(:closed) { [FileUtils.mkdir_p(at(".codex/skills/z")).first] }

      it("takes the rest") { expect([attempt, vendored]).to match([have_attributes(message: /not gathered: z;/, exit_code: 1), %w[skills/claude/fine/SKILL.md]]) }

      it "says so" do
        attempt
        expect(output).to include("~/.codex/skills/z not taken: this folder cannot be read")
      end

      it "passes over it with --except" do
        described_class.new(paths:, reporter:, prompt:).call(except: ["~/.codex/skills/z"])
        expect(vendored).to eq(%w[skills/claude/fine/SKILL.md])
      end
    end

    context "when it is an agent's whole folder" do
      let(:closed) { [FileUtils.mkdir_p(at(".codex/skills")).first && at(".codex")] }

      it("takes the rest") { expect([attempt, vendored]).to match([have_attributes(message: /\.codex/), %w[skills/claude/fine/SKILL.md]]) }
    end

    context "when it is a file in a skill" do
      let(:closed) { [skill(".codex/skills/half") && file(".codex/skills/half/notes.md")] }

      it("takes the rest") { expect([attempt, vendored]).to match([have_attributes(message: /half/), %w[skills/claude/fine/SKILL.md]]) }

      it "says which" do
        attempt
        expect(output).to match(%r{~/.codex/skills/half not taken: it cannot be read: .*notes.md})
      end
    end
  end

  describe "a skill another source has as well" do
    before do
      install_with_dota("tidy")
      file(".local/share/dot-agent/.sources/manifest.json", JSON.generate(paths: { File.join(paths.skills, "tidy") => "upstream" }))
    end

    it "says that the gathered one will be installed instead" do
      skill(".codex/skills/tidy", "mine")
      gather
      expect(output).to include("tidy: `install` will take yours, from ~/.codex/skills/tidy, instead of the one from upstream")
    end

    context "when the gem ships it and nothing was installed yet" do
      let(:configuration) { "agents: []\nsources:\n  - name: dota\n    type: skills\n    bundled: true\n" }

      it "says so too" do
        skill(".codex/skills/#{Dir.children(paths.skills_source).min}")
        gather
        expect(output).to include("instead of the one from dota")
      end
    end
  end

  describe "a profile that is not ready" do
    it "refuses an invalid configuration before anything" do
      File.write(paths.config_file, "sources: nope\n")
      expect { expect(attempt).to be_a(Dot::Agent::ConfigError) }.not_to(change { snapshot })
    end

    it "refuses without a profile" do
      FileUtils.rm_rf(profile)
      expect(attempt).to be_a(Dot::Agent::ConfigError)
    end

    it "refuses a damaged install record" do
      file(".agents/.dot-agent-installed.csv", "nonsense\n")
      expect(attempt).to be_a(Dot::Agent::ConfigError)
    end
  end
end
