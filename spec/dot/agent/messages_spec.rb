# frozen_string_literal: true

# dot-agent has no --force: the flags are --overwrite and --refetch, and the
# CLI rules forbid --force. No message, and no comment that explains one, may
# tell a user to pass it.
RSpec.describe "messages in lib/" do # rubocop:disable RSpec/DescribeClass
  subject { Dir.glob(File.expand_path("../../../lib/**/*.rb", __dir__)).select { File.read(it).include?("--force") } }

  it { is_expected.to be_empty }
end
