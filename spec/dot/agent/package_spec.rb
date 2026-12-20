# frozen_string_literal: true

require "rubygems/package"
require "tmpdir"

# The privacy gate: the gem is public, so the artifact `gem build` makes must
# hold nobody's personal data. It checks for personal data only. Links to the
# author's public projects and the copyright lines are legitimate, and the
# gem's own skills all ship.
#
# The names to look for come from a forbidden-identities file outside the
# repository, since writing them here would publish them: DOT_AGENT_FORBIDDEN
# names one, otherwise ~/.agents/context/forbidden-identities.md is used when
# it exists. Every bullet under its first two sections is a name or an email.
# A machine without the file skips that one example, so CI still builds.
RSpec.describe "the packaged gem" do
  subject(:files) { Dir.glob("**/*", base: extracted, flags: File::FNM_DOTMATCH).select { File.file?(path(it)) } }

  let(:directory) { Dir.mktmpdir("dot-agent-package") }
  let(:extracted) { File.join(directory, "contents") }
  let(:artifact) { File.join(directory, "dot-agent.gem") }
  let(:specification) { Gem::Specification.load("dot-agent.gemspec") }
  # Addresses that are placeholders by definition, or a service's no-reply address.
  let(:placeholder_email) do
    /@(example\.(com|org|net|invalid)|[a-z0-9-]+\.example|manchester\.edu|users\.noreply\.github\.com)\z/i
  end
  # The name of the gem this one replaced, in every spelling, built from
  # fragments so that this file does not contain it either.
  let(:retired_name) do
    first = "agent"
    last = "sync"
    Regexp.new("#{first}(?:[-_ ]|::)?#{last}|n#{last}", Regexp::IGNORECASE)
  end
  let(:forbidden_file) do
    ENV.fetch("DOT_AGENT_FORBIDDEN", File.join(Dir.home, ".agents", "context", "forbidden-identities.md"))
  end
  let(:forbidden) do
    File.read(forbidden_file).split(/^## /).first(2).join.scan(/^- (.+)$/).flatten
        .map { it.delete("`").strip }.reject { it.empty? || it.start_with?("List ", "(") }
  end

  before do
    Gem::Package.build(specification, false, false, artifact)
    Gem::Package.new(artifact).extract_files(extracted)
  end

  after { FileUtils.remove_entry(directory) }

  # @param name [String] a path inside the artifact
  # @return [String]
  def path(name) = File.join(extracted, name)

  # @param name [String] a path inside the artifact
  # @return [String, nil] the file's text, or nil when it is binary
  def text_of(name)
    text = File.binread(path(name)).force_encoding(Encoding::UTF_8)
    text if text.valid_encoding?
  end

  # @return [Array<Array(String, String)>] every line of every text file, as [file, line],
  #   leaving out the copyright and authorship lines, which name the author on purpose
  def lines
    files.flat_map do |name|
      text = text_of(name)
      next [] unless text

      text.lines.grep_v(/©|\bCopyright\b|spec\.authors/).map { [name, it] }
    end
  end

  it { is_expected.to match_array(specification.files) }

  it("ships only the library, the executable, resources and the top-level documents") do
    expect(files).to all(match(%r{\A((lib|exe|resources)/.+|README\.md|CHANGELOG\.md|LICENSE\.txt)\z}))
  end

  it { is_expected.to include("exe/dota") }
  it { expect(specification.executables).to eq(["dota"]) }
  it { is_expected.to include("resources/config/AGENTS.md", "resources/configuration.example.yml") }
  it { is_expected.to include("resources/profile/.dot-agent.yml", "resources/profile/config/AGENTS.md") }
  it("ships every skill in the repository") { is_expected.to include(*Dir.glob("resources/skills/*/SKILL.md")) }
  it("ships every skill's references") { is_expected.to include(*Dir.glob("resources/skills/*/references/*.md")) }
  it("ships no skill evals") { expect(files.grep(%r{\Aresources/skills/[^/]+/evals/})).to be_empty }

  it "ships no configuration, secrets file, key or context outside the profile template" do
    expect(files.grep(%r{(\A|/)(configuration\.yml|\.env(\.[^/]*)?|[^/]*\.(key|pem))\z|\Aresources/context/})).to be_empty
  end

  it "ships the forbidden-identities file only as an empty template" do
    expect(File.read(path("resources/profile/context/forbidden-identities.md"))).to include("Alan Turing")
  end

  it "holds no home directory paths" do
    expect(lines.select { it.last.match?(%r{/(Users|home)/(?!you\b|alan\b)[a-z][\w.-]*}) }).to be_empty
  end

  # An address ends in a letters-only top-level domain, so a versioned
  # Homebrew formula such as python@3.13 is not one.
  it "holds no real email address" do
    addresses = lines.flat_map { |name, line| line.scan(/[\w.%+-]+@[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}\b/i).map { [name, it] } }
    expect(addresses.reject { it.last.match?(placeholder_email) || it.last.start_with?("git@") }).to be_empty
  end

  it "holds no name or address from the forbidden-identities file" do
    skip "no forbidden-identities file at #{forbidden_file}; set DOT_AGENT_FORBIDDEN to check" unless File.file?(forbidden_file)

    hits = forbidden.flat_map { |entry| lines.select { it.last.match?(/(?<![\w.])#{Regexp.escape(entry)}(?!\w)/) } }
    expect(hits).to be_empty
  end

  it "holds no private key" do
    expect(lines.select { it.last.include?("PRIVATE KEY-----") }).to be_empty
  end

  it "names the retired gem in no file name and no file content" do
    mentions = files.select { it.match?(retired_name) || text_of(it)&.match?(retired_name) }
    expect(mentions).to be_empty
  end
end
