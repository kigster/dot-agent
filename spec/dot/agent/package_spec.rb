# frozen_string_literal: true

require "rubygems/package"
require "tmpdir"

# Builds the gem once for the whole run, in a temporary directory, and answers
# questions about the artifact. The build prints nothing.
module PackagedGem
  GEMSPEC = "dot-agent.gemspec"

  # @return [String] the directory the artifact was extracted into
  def self.extracted = build.then { @extracted }

  # @return [Gem::Specification] the specification stored inside the artifact
  def self.specification = build.then { @specification }

  # @return [Gem::Specification] the specification as the repository's gemspec loads
  def self.source_specification = Gem::Specification.load(GEMSPEC)

  # @return [void]
  def self.build
    return if @extracted

    directory = Dir.mktmpdir("dot-agent-package")
    at_exit { FileUtils.remove_entry(directory) }
    artifact = File.join(directory, "dot-agent.gem")
    Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) do
      Gem::Package.build(source_specification, false, false, artifact)
    end
    Gem::Package.new(artifact).extract_files(File.join(directory, "contents"))
    @specification = Gem::Package.new(artifact).spec
    @extracted = File.join(directory, "contents")
  end
end

# The privacy gate: the gem is public, so the artifact `gem build` makes must
# hold nobody's personal data. It checks for personal data only. Links to the
# author's public projects are legitimate, and the gem's own skills all ship.
#
# The author's own name is allowed on copyright lines (`©` and `Copyright`),
# where it is cut out before the line is checked; everything else on such a
# line is checked like any other line.
#
# The names to look for come from a forbidden-identities file outside the
# repository, since writing them here would publish them: DOT_AGENT_FORBIDDEN
# names one, otherwise ~/.agents/context/forbidden-identities.md is used when
# it exists. Every bullet under its `Names` and `Email` headings is a name or
# an email. With no file the example skips; a file that lists nothing fails it.
RSpec.describe "the packaged gem" do
  subject(:files) { Dir.glob("**/*", base: PackagedGem.extracted, flags: File::FNM_DOTMATCH).select { File.file?(path(it)) } }

  # Addresses that are placeholders by definition, or a service's no-reply address.
  let(:placeholder_email) do
    /@(example\.(com|org|net|invalid)|[a-z0-9-]+\.example|manchester\.edu|users\.noreply\.github\.com)\z/i
  end
  # The name of the gem this one replaced, in every spelling, built from
  # fragments so that this file does not contain it either. No word
  # boundaries: a substring is a mention.
  let(:retired_name) do
    first = "agent"
    last = "sync"
    Regexp.new("#{first}(?:[-_ ]|::)?#{last}|n#{last}", Regexp::IGNORECASE)
  end
  let(:home_path) { %r{/(?:Users|home)/(?!(?i:you|alan)(?![\w-]|\.\w))[a-zA-Z][\w.-]*|C:\\Users\\} }
  let(:secret) do
    /-----BEGIN [A-Z ]*PRIVATE KEY|sk-ant-[\w-]{8,}|\bAKIA[0-9A-Z]{16}\b|\bghp_[A-Za-z0-9]{20,}/
  end
  let(:forbidden_file) do
    ENV.fetch("DOT_AGENT_FORBIDDEN", File.join(Dir.home, ".agents", "context", "forbidden-identities.md"))
  end
  let(:forbidden) { listed_in(File.read(forbidden_file)).reject { it.start_with?("List ", "(") } }
  let(:authors) { PackagedGem.source_specification.authors }

  # @param name [String] a path inside the artifact
  # @return [String]
  def path(name) = File.join(PackagedGem.extracted, name)

  # @param markdown [String] a forbidden-identities file
  # @return [Array<String>] every bullet under a heading that starts with Names or Email,
  #   one a formatter wrapped over several lines joined into one
  def listed_in(markdown)
    markdown.split(/^## /).grep(/\A(Names|Email)/i)
            .flat_map { it.scan(/^- (.+(?:\n[ \t]+(?![-*+#] |\d+\. )\S.*)*)/).flatten }
            .map { it.delete("`").split.join(" ") }.reject(&:empty?)
  end

  # @param name [String] a name or an email
  # @return [Regexp] a mention of it, also one wrapped over two lines, with the marks of a comment, a
  #   quotation or a string between them. At least one is whitespace, so a slug is no mention.
  def mention_of(name)
    marks = %q{[\s#*>/;%!<+"'\\\\-]*}
    gap = "#{marks}(?:\\s|\\\\n)#{marks}"
    Regexp.new("(?<![\\w.])#{name.split.map { Regexp.escape(it) }.join(gap)}(?!\\w)", Regexp::IGNORECASE)
  end

  # @param name [String] a path inside the artifact
  # @return [String, nil] the file's text, or nil when it is binary
  def text_of(name)
    text = File.binread(path(name)).force_encoding(Encoding::UTF_8)
    text if text.valid_encoding?
  end

  # @return [Array<Array(String, String)>] the gem's metadata fields as [label, text], authors left out
  def metadata
    specification = PackagedGem.specification
    values = [specification.summary, specification.description, specification.homepage, *specification.email,
              *specification.metadata.values]
    values.compact.map { ["gem metadata", it.to_s] }
  end

  # @return [Array<Array(String, String)>] every text file and metadata field as [name, text]
  def texts
    files.filter_map { |name| (text = text_of(name)) && [name, text] } + metadata
  end

  # @return [Array<Array(String, String)>] every line of every text file, as [file, line]. On a
  #   copyright line only the author's own name is cut out; the rest is still checked.
  def lines
    texts.flat_map do |name, text|
      text.lines.map do |line|
        line = line.gsub(Regexp.union(authors), "") if line.match?(/©|\bCopyright\b/)
        [name, line]
      end
    end
  end

  # @param pairs [Array<Array(String, String)>] lines or metadata fields, as [name, text]
  # @return [Hash{String => String}] everything under one name as one text, so a wrapped name is found
  def whole(pairs) = pairs.group_by(&:first).transform_values { |under| under.map(&:last).join("\n") }

  # @return [Array<String>] the files git tracks that belong in the gem, found without the gemspec
  def shippable
    tracked = IO.popen(%w[git ls-files -z], err: IO::NULL) { |ls| ls.readlines("\x0", chomp: true) }
    tracked.select { it.start_with?("lib/", "exe/", "resources/", "vendor/merbmaid/", "vendor/gitleaks/") && !it.match?(%r{\Aresources/skills/[^/]+/evals/}) }
  end

  it { is_expected.to include(*shippable) }

  it("ships only the library, the executables, resources, what is vendored, the documents and the Rakefile") do
    expect(files).to all(match(%r{\A((lib|exe|resources|vendor/merbmaid|vendor/gitleaks)/.+|docs/dota-explanation\.adoc|README\.md|CHANGELOG\.md|LICENSE\.txt|Rakefile)\z}))
  end

  it { is_expected.to include("README.md", "CHANGELOG.md", "LICENSE.txt", "Rakefile") }
  it { is_expected.to include("exe/dota", "exe/pr-review-labels", "resources/config/AGENTS.md", "resources/configuration.example.yml", "resources/configurations/ruby.yml") }
  it { expect(PackagedGem.specification.executables).to eq(%w[dota pr-review-labels]) }

  it { is_expected.to include("docs/dota-explanation.adoc", "vendor/merbmaid/lib/merbmaid.rb", "vendor/merbmaid/LICENSE", "vendor/gitleaks/rules.json", "vendor/gitleaks/LICENSE") }
  it { is_expected.to include("resources/concept/1-set-up.mmd", "resources/concept/2-keep-in-step.mmd", "resources/concept/3-bring-your-skills.mmd") }
  it("ships the page the flowcharts go into") { is_expected.to include("resources/concept/mermaid.html.erb") }

  it { is_expected.to include("resources/hooks/runtime.ts", "resources/hooks/amp.ts", "resources/hooks/opencode.ts", "resources/hooks/pi.ts") }
  it { is_expected.to include("resources/profile/.dot-agent.yml", "resources/profile/config/AGENTS.md") }
  it("ships every skill in the repository") { is_expected.to include(*shippable.grep(%r{\Aresources/skills/[^/]+/SKILL\.md\z})) }
  it("ships every skill's references") { is_expected.to include(*shippable.grep(%r{\Aresources/skills/[^/]+/references/.+\.md\z})) }
  it("ships no skill evals") { expect(files.grep(%r{\Aresources/skills/[^/]+/evals/})).to be_empty }

  it "ships no configuration, secrets file, key or context outside the profile template" do
    expect(files.grep(%r{(\A|/)(configuration\.yml|\.env(\.[^/]*)?|[^/]*\.(key|pem))\z|\Aresources/context/})).to be_empty
  end

  it "ships the forbidden-identities file only as a template whose every bullet is a placeholder" do
    bullets = listed_in(File.read(path("resources/profile/context/forbidden-identities.md")))
    expect(bullets).to all(start_with("("))
  end

  # The checks themselves, against text that has slipped past them.
  describe "the reading of a forbidden-identities file" do
    subject { listed_in("# Forbidden\n\n## Names\n\n- Alan Mathison\n  Turing\n- `Ada Lovelace`\n\nA note.\n\n## Notes\n\n- Bombe\n") }

    it("joins an entry a formatter wrapped") { is_expected.to eq(["Alan Mathison Turing", "Ada Lovelace"]) }

    ["A sentence.", "1. One", "### More", "  - Nested", "  1. Nested"].each do |line|
      describe "with #{line.inspect} right after an entry" do
        subject { listed_in("## Names\n\n- Alan Turing\n#{line}\n") }

        it { is_expected.to include("Alan Turing") }
      end
    end
  end

  describe "an email in the gem's metadata, right after the homepage" do
    subject { whole([["gem metadata", "https://example.com/dot-agent"], ["gem metadata", "ada.lovelace@example.com"]])["gem metadata"] }

    it { is_expected.to match(mention_of("ada.lovelace@example.com")) }
  end

  describe "the pattern of a listed name" do
    subject { mention_of("Alan Turing") }

    it { is_expected.to match("by Alan Turing.").and match("by ALAN\n  turing").and match("# by Alan\n# Turing") }
    it { is_expected.not_to match("Alan Turingson") }
    it("leaves a slug alone") { is_expected.not_to match("alan-turing") }

    # One for each comment style, and string continuation, in the files the gem ships.
    {
      "TypeScript" => "// by Alan\n// Turing", "a block comment" => "/* Alan\n * Turing */", "SQL" => "-- Alan\n-- Turing",
      "ini" => "; Alan\n; Turing", "Mermaid" => "%% Alan\n%% Turing", "ERB" => "<%# Alan %>\n<%# Turing %>",
      "HTML" => "<!-- Alan -->\n<!-- Turing -->", "Rust" => "//! Alan\n//! Turing", "a Ruby string" => "\"Alan \" \\\n  \"Turing\"",
      "a JavaScript string" => "'Alan ' +\n  'Turing'", "JSON" => "\"Alan\\nTuring\""
    }.each do |style, text|
      it("finds it wrapped in #{style}") { is_expected.to match(text) }
    end
  end

  describe "the home directory pattern" do
    subject { home_path }

    %w[/home/alan.smith /Users/alan-smith/x /home/alan_s /home/youssef /Users/ada].each { |text| it { is_expected.to match(text) } }
    ["/home/alan/.agents", "/Users/you", "in /home/alan.", "`/Users/Alan`"].each { |text| it { is_expected.not_to match(text) } }
  end

  it "holds no home directory paths" do
    expect(lines.select { it.last.match?(home_path) }).to be_empty
  end

  # An address ends in a letters-only top-level domain, so a versioned
  # Homebrew formula such as python@3.13 is not one.
  it "holds no real email address" do
    addresses = lines.flat_map { |name, line| line.scan(/[\w.%+-]+@[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}\b/i).map { [name, it] } }
    expect(addresses.reject { it.last.match?(placeholder_email) || it.last.start_with?("git@") }).to be_empty
  end

  it "holds no name or address from the forbidden-identities file" do
    skip "no forbidden-identities file at #{forbidden_file}; set DOT_AGENT_FORBIDDEN to check" unless File.file?(forbidden_file)

    expect(forbidden).not_to be_empty, "#{forbidden_file} lists no name or email: fill it in, or remove the file"
    patterns = forbidden.map { mention_of(it) }
    expect(whole(lines).flat_map { |name, text| patterns.filter_map { [name, text[it]] if text.match?(it) } }).to be_empty
  end

  it "holds no private key or access token" do
    # The rules that find a secret spell out how one begins.
    expect(lines.reject { it.first == "vendor/gitleaks/rules.json" }.select { it.last.match?(secret) }).to be_empty
  end

  it "names the retired gem in no file name, file content or metadata field" do
    mentions = files.grep(retired_name) + texts.select { it.last.match?(retired_name) }.map(&:first)
    expect(mentions).to be_empty
  end
end
