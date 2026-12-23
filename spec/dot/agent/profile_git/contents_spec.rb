# frozen_string_literal: true

# How the blobs are shared out over calls of `git cat-file`, and what is made
# of the answers git gives only when something broke. The real git is in
# profile_git_spec.
RSpec.describe Dot::Agent::ProfileGit::Contents do
  subject(:contents) { described_class.new(limit: 10) { |*arguments, stdin:| [answer(arguments, stdin), said] } }

  let(:one) { "a" * 40 }
  let(:other) { "b" * 40 }
  let(:third) { "c" * 40 }
  let(:blobs) { { one => "x\0y", other => "" } }
  let(:names) { blobs.keys }
  let(:said) { "" }
  let(:asked) { [] }
  let(:broken) { {} }
  let(:read) { [].tap { |found| contents.each(names) { |*blob| found << blob } } }

  # @param arguments [Array<String>] of git
  # @param stdin [String] the names it is asked for
  # @return [String] what git prints
  def answer(arguments, stdin)
    asked << [arguments[1], stdin.lines(chomp: true)]
    broken.fetch(arguments[1]) do
      stdin.lines(chomp: true).map { "#{it} blob #{blobs[it].bytesize}\n#{"#{blobs[it]}\n" if arguments[1] == "--batch"}" }.join
    end
  end

  it("gives each blob with its bytes") { expect(read).to eq([[one, "x\0y"], [other, ""]]) }

  describe "with no names" do
    let(:names) { [] }

    it("asks git nothing") { expect { read }.not_to change(asked, :size) }
  end

  describe "a name given twice" do
    let(:names) { [one, other, one] }

    it("is read once") { expect(read.map(&:first)).to eq([one, other]) }
  end

  describe "blobs that are too much for one call" do
    let(:blobs) { { one => "x" * 6, other => "y" * 4, third => "z" * 30, "d" * 40 => "last" } }

    it("are read in calls that stay within the limit, a larger one by itself") do
      expect { read }.to change { asked }.to([["--batch-check", names], ["--batch", [one, other]], ["--batch", [third]], ["--batch", ["d" * 40]]])
    end

    it("are all given, in order") { expect(read).to eq(blobs.to_a) }
  end

  {
    "that stops before the content ends" => ["--batch", ->(one, _) { "#{one} blob 9\nhunter2\n" }, "%<one>s cut short"],
    "that stops after the first object" => ["--batch", ->(one, _) { "#{one} blob 7\nhunter2\n" }, "no answer for %<other>s"],
    "that names another object" => ["--batch", ->(_, other) { "#{other} blob 7\nhunter2\n" * 2 }, "no answer for %<one>s"],
    "of a tree" => ["--batch", ->(one, _) { "#{one} tree 7\nhunter2\n" }, "%<one>s tree 7"],
    "without a size" => ["--batch", ->(one, _) { "#{one} blob\nhunter2\n" }, "no answer for %<one>s"],
    "without the newline after the content" => ["--batch", ->(one, other) { "#{one} blob 6\nhunter2#{other} blob 0\n\n" }, "%<one>s cut short"],
    "that is no header, and no UTF-8" => ["--batch", ->(*) { "\xFF hunter2\n" }, "no answer for %<one>s"],
    "that it is missing" => ["--batch-check", ->(one, _) { "#{one} missing\n" }, "%<one>s missing"],
    "with no sizes" => ["--batch-check", ->(*) { "" }, "no answer for %<one>s"]
  }.each do |what, (call, made, told)|
    describe "an answer #{what}" do
      let(:broken) { { call => made.call(one, other) } }

      it "names the object, and nothing a file holds" do
        expect { read }.to raise_error(Dot::Agent::ConfigError, "git could not read the state of your profile: #{format(told, one:, other:)}")
      end
    end
  end

  describe "an answer git explains on stderr" do
    let(:broken) { { "--batch-check" => "#{one} missing\n" } }
    let(:said) { "error: inflate: data stream error\n" }

    it { expect { read }.to raise_error(Dot::Agent::ConfigError, /: #{one} missing: error: inflate: data stream error\z/) }
  end
end
