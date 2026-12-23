# frozen_string_literal: true

# dot-agent has no --force: the flags are --overwrite and --refetch, and the
# CLI rules forbid --force. No message, and no comment that explains one, may
# tell a user to pass it. git's own `--force-with-lease`, which overwrites only
# what it was told is there, is another flag.
RSpec.describe "messages in lib/" do # rubocop:disable RSpec/DescribeClass
  subject { Dir.glob(File.expand_path("../../../lib/**/*.rb", __dir__)).select { File.read(it).match?(/--force(?!-with-lease)/) } }

  it { is_expected.to be_empty }
end
