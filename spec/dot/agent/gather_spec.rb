# frozen_string_literal: true

require_relative "gather/gathering_home"

RSpec::Matchers.define_negated_matcher(:not_include, :include)

# Somebody's skills from before dota, copied into a real profile repository.
RSpec.describe Dot::Agent::Gather do
  include_context "with a gathering home"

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

    it "completes a run that stopped before the configuration was written" do
      skill(".config/dot-agent/profile/src/vendor/skills/claude/blah", "old")
      gather
      expect([sources.map { it["name"] }, output]).to match([%w[vendor-skills], /blah is already in your profile/])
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
      file(".claude/skills/fine/config.rb", "api_key = 'abcdefghijklmnop'\n")
      file(".claude/skills/fine/.env", "A=1\n")
      gather
    end

    it("names the files, not the secret") { expect(output).to include("~/.claude/skills/fine/config.rb looks like it holds a password").and(not_include("abcdefgh")) }
    it("says what git will not take along") { expect(output).to include("git ignores src/vendor/skills/claude/fine/.env") }
    it("does not offer to commit them") { expect(prompt).not_to have_received(:yes?) }
    it("says how to") { expect(output).to match(/git -C .* add/) }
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
      described_class.new(paths:, reporter:, prompt: nil).call(except: [at(".claude")])
      expect(output).not_to include("not committed")
    end

    it "prints the commands for those paths without a terminal" do
      described_class.new(paths:, reporter:, prompt: nil).call
      expect(output).to include("add --all -- src/vendor/skills/claude/fine\\[1\\] config/configuration.yml && git -C")
    end

    it "does not undo the gathering when git cannot commit" do
      File.write(File.join(profile, ".git/index.lock"), "")
      expect([attempt&.message, vendored.size]).to match([/\Agathering finished, but/, 1])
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
