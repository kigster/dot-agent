# frozen_string_literal: true

require "socket"
require "stringio"
require "tmpdir"

load File.expand_path("../bin/release-tag", __dir__) unless defined?(ReleaseTag)

# `bin/release-tag` against a bare origin on disk and a server that plays RubyGems.
RSpec.describe ReleaseTag do
  subject(:release) { described_class.new(version: "1.0.0", repository: work, rubygems:, environment: HermeticGit::ENVIRONMENT, stderr:) }

  let(:root) { Dir.mktmpdir("release-tag") }
  let(:origin) { File.join(root, "origin.git") }
  let(:work) { File.join(root, "work") }
  let(:stderr) { StringIO.new }
  let(:said) { stderr.string }
  let(:answer) { "404 Not Found" }
  let(:server) { TCPServer.new("127.0.0.1", 0) }
  let(:rubygems) { "http://127.0.0.1:#{server.addr[1]}" }
  let(:asked) { [] }
  let(:first) { git(work, "rev-parse", "HEAD~1") }
  let(:head) { git(work, "rev-parse", "HEAD") }

  before do
    git(root, "init", "-q", "--bare", "-b", "main", origin)
    git(root, "init", "-q", "-b", "main", work)
    %w[one two].each { HermeticGit.commit_all(work, it) }
    git(work, "remote", "add", "origin", origin)
    git(work, "push", "-q", "-u", "origin", "main")
    Thread.new do
      loop do
        client = server.accept
        asked << client.gets
        client.write("HTTP/1.1 #{answer}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        client.close
      end
    rescue IOError, SystemCallError
      nil
    end
  end

  after do
    server.close unless server.closed?
    FileUtils.remove_entry(root)
  end

  def git(dir, *) = HermeticGit.git(dir, *).strip

  # @return [Array<String>] the commit of the tag here and on origin
  def tagged = [work, origin].map { git(it, "rev-parse", "v1.0.0^{commit}") }

  # @return [Array<String>] every ref of origin but the tag
  def others = git(origin, "for-each-ref").lines.map(&:chomp).grep_v(%r{refs/tags/v1\.0\.0$})

  # @return [Array<String>] the tag object here and on origin
  def objects = [work, origin].map { git(it, "rev-parse", "v1.0.0") }

  describe "#check" do
    it "says nothing of a clean, pushed checkout, and asks for this version", :aggregate_failures do
      release.check
      expect(said).to eq("")
      expect(asked).to eq(["GET /api/v2/rubygems/dot-agent/versions/1.0.0.json HTTP/1.1\r\n"])
    end

    it "warns in one line about uncommitted changes" do
      File.write(File.join(work, "new.rb"), "")
      release.check
      expect(said).to match(/\Arelease-tag: warning: uncommitted changes would ship.*\n\z/)
    end

    it "warns in one line about a HEAD that is not pushed" do
      HermeticGit.commit_all(work, "three")
      release.check
      expect(said).to match(/\Arelease-tag: warning: HEAD is not pushed.*\n\z/)
    end

    it "does not mind a tag" do
      git(work, "tag", "v1.0.0", "HEAD~1")
      expect { release.check }.not_to raise_error
    end

    describe "a version RubyGems has" do
      let(:answer) { "200 OK" }

      it { expect { release.check }.to raise_error(described_class::Stop, /1\.0\.0 is on RubyGems already/) }

      it "is not tagged", :aggregate_failures do
        expect { release.tag }.to raise_error(described_class::Stop)
        expect(git(work, "tag") + git(origin, "tag")).to eq("")
      end
    end

    describe "a RubyGems that is in trouble" do
      let(:answer) { "503 Service Unavailable" }

      it("is a warning") { expect { release.check }.to change(stderr, :string).to(/warning: RubyGems answered 503/) }
    end

    it "warns when RubyGems cannot be reached, and goes on" do
      rubygems.then { server.close }
      release.tag
      expect([said, tagged]).to match([/warning: RubyGems cannot be reached/, [head, head]])
    end
  end

  describe "#tag" do
    it "makes an annotated tag at HEAD and pushes it alone", :aggregate_failures do
      git(work, "tag", "another")
      expect { release.tag }.not_to(change { others })
      expect(tagged).to eq([head, head])
      expect(git(origin, "cat-file", "-t", "v1.0.0")).to eq("tag")
    end

    it "changes nothing the second time" do
      release.tag
      expect { release.tag }.not_to(change { objects })
    end

    it "pushes a tag an earlier run made and could not push" do
      git(work, "tag", "-a", "v1.0.0", "-m", "mine")
      expect { release.tag }.not_to(change { git(work, "rev-parse", "v1.0.0") })
      expect(objects.uniq.size).to eq(1)
    end

    { "none" => %w[tag -d v1.0.0], "a stale one" => %w[tag -f v1.0.0 HEAD~1] }.each do |what, change|
      it "takes origin's tag when that is at HEAD and this checkout has #{what}", :aggregate_failures do
        release.tag
        git(work, *change)
        expect { release.tag }.not_to(change { git(origin, "rev-parse", "v1.0.0") })
        expect(objects.uniq.size).to eq(1)
      end
    end

    # As 1.1.0 was: tagged and pushed, never published, then fixed by one more commit.
    { "an annotated" => %w[-a -m old], "a plain" => [] }.each do |kind, options|
      it "moves #{kind} tag, pushed and not on RubyGems, to a later release commit, and says so", :aggregate_failures do
        git(work, "tag", *options, "v1.0.0", "HEAD~1")
        git(work, "push", "-q", "origin", "v1.0.0")
        expect { release.tag }.not_to(change { others })
        expect(tagged).to eq([head, head])
        expect(said).to include("moved v1.0.0 here from #{first[0, 7]} to #{head[0, 7]}", "moved v1.0.0 on origin from #{first[0, 7]} to #{head[0, 7]}")
      end
    end

    describe "when origin refuses the push" do
      let(:hook) { File.join(origin, "hooks/pre-receive") }

      before do
        FileUtils.mkdir_p(File.dirname(hook))
        File.write(hook, "#!/bin/sh\nexit 1\n")
        File.chmod(0o755, hook)
      end

      it "stops, and works the next time", :aggregate_failures do
        expect { release.tag }.to raise_error(described_class::Stop, /git push failed/)
        File.delete(hook)
        release.tag
        expect(tagged).to eq([head, head])
      end
    end
  end
end
