# frozen_string_literal: true

require_relative "../../integration/mutation_test"

# `bin/integration-mutations` takes minutes, so these examples cover only how
# it reads a transcript, and that its list names real steps and files.
RSpec.describe Integration::MutationTest do
  describe ".checks" do
    subject(:checks) { described_class.checks(transcript, "FAILED") }

    let(:transcript) do
      <<~TEXT
          FAILED  dota is the one this gem installed
        # 3/12 install puts everything the configuration names in place
          ok  Claude finds every skill
          FAILED  ~/AGENTS.md is the one AGENTS.md
      TEXT
    end

    it { is_expected.to eq([["setup", "dota is the one this gem installed"], ["install", "~/AGENTS.md is the one AGENTS.md"]]) }
  end

  describe "the mutations" do
    subject(:mutations) { Integration::MUTATIONS }

    it { expect(mutations.map(&:step).uniq - ["setup"]).to match_array(Integration::Journey::STEPS) }

    # Here, so that a refactoring that moves an edited line fails in its own pull request.
    it "all still find the text they replace" do
      expect(mutations.filter_map { it.stale(described_class::ROOT) }.join("\n\n")).to eq("")
    end
  end

  describe "a mutation whose text is not there exactly once" do
    subject(:problem) { mutation.stale(root) }

    let(:mutation) { Integration::Mutation.new(step: "push", check: "the remote holds the commit", file: "push.rb", from: "git.push", to: "") }
    let(:root) { Dir.mktmpdir("stale-mutation") }
    let(:text) { "git.push\n" }

    before { File.write(File.join(root, "push.rb"), text) }

    after { FileUtils.remove_entry(root) }

    it { is_expected.to be_nil }

    context "when the line moved away" do
      let(:text) { "pusher.call\n" }

      it { is_expected.to match(/\Apush\.rb says "git\.push" 0 times, not once.*push: the remote holds the commit.*update.*just integration-mutations/m) }
    end

    context "when a second line says the same" do
      let(:text) { "git.push\ngit.push\n" }

      it { is_expected.to start_with('push.rb says "git.push" 2 times, not once') }
    end

    context "when the file is gone" do
      before { File.delete(File.join(root, "push.rb")) }

      it { is_expected.to start_with("push.rb is gone") }
    end
  end

  # As in a git hook, which has GIT_DIR and GIT_INDEX_FILE set: they win over `git -C`.
  describe "a copy of the checkout, made while git is tied to another repository" do
    let(:root) { Dir.mktmpdir("tied-git") }
    let(:other) { File.join(root, "other", ".git") }
    let(:copy) { File.join(root, "copy") }
    let(:tied) { { "GIT_DIR" => other, "GIT_INDEX_FILE" => File.join(other, "index") } }
    let(:saved) { ENV.to_h.slice(*tied.keys) }

    before do
      HermeticGit.git(root, "init", "--quiet", File.dirname(other))
      FileUtils.mkdir_p(copy)
      saved
      ENV.update(tied)
      described_class.new.copy_checkout(copy)
    end

    after do
      tied.each_key { ENV[it] = saved[it] }
      FileUtils.remove_entry(root)
    end

    it "has its own index, and leaves the other repository's alone" do
      expect([copy, File.dirname(other)].map { File.exist?(File.join(it, ".git", "index")) }).to eq([true, false])
    end
  end
end
