# frozen_string_literal: true

RSpec.describe Dot::Agent::Configure::Resolver do
  subject(:invocation) { described_class.new(env).call("c.yml", with:) }

  let(:bin) { File.realpath(Dir.mktmpdir("resolver-")) }
  let(:env) { { "PATH" => bin } }
  let(:with) { nil }

  before do
    %w[code vim emacs gvim zed subl mate idea bbedit].each do |name|
      File.write(File.join(bin, name), "")
      FileUtils.chmod(0o755, File.join(bin, name))
    end
  end

  after { FileUtils.remove_entry(bin) }

  describe "--with vscode" do
    let(:with) { "vscode" }

    its(:argv) { is_expected.to eq([File.join(bin, "code"), "--wait", "c.yml"]) }
    its(:typed) { is_expected.to eq(%w[code --wait c.yml]) }
  end

  describe "$VISUAL over $EDITOR" do
    let(:env) { { "PATH" => bin, "VISUAL" => "vim -u NONE", "EDITOR" => "emacs" } }

    its(:argv) { is_expected.to eq([File.join(bin, "vim"), "-u", "NONE", "c.yml"]) }
    its(:typed) { is_expected.to eq(%w[vim -u NONE c.yml]) }
  end

  {
    "code" => %w[code --wait c.yml],
    "code -n" => %w[code --wait -n c.yml],
    "code -n --wait" => %w[code -n --wait c.yml],
    "code -w" => %w[code -w c.yml],
    "code -nw" => %w[code -nw c.yml],
    "zed -n" => %w[zed --wait -n c.yml],
    "zed -nw" => %w[zed -nw c.yml],
    "subl -nw" => %w[subl -nw c.yml],
    "mate --no-wait" => %w[mate --no-wait c.yml],
    "idea" => %w[idea --wait c.yml],
    "idea -w" => %w[idea --wait -w c.yml],
    "idea --wait" => %w[idea --wait c.yml],
    "bbedit" => %w[bbedit --wait c.yml],
    "gvim -gf" => %w[gvim -gf c.yml],
    "gvim -font Monaco" => %w[gvim -f -font Monaco c.yml],
    "gvim" => %w[gvim -f c.yml],
    "gvim --nofork" => %w[gvim --nofork c.yml]
  }.each do |value, typed|
    describe "$EDITOR=#{value}, which returns at once unless told to wait" do
      let(:env) { { "PATH" => bin, "EDITOR" => value } }

      its(:typed) { is_expected.to eq(typed) }
      its(:argv) { is_expected.to eq([File.join(bin, typed.first), *typed.drop(1)]) }
    end
  end

  describe "a quoted argument" do
    let(:env) { { "PATH" => bin, "EDITOR" => "'vim' 'two words'" } }

    its(:argv) { is_expected.to eq([File.join(bin, "vim"), "two words", "c.yml"]) }
  end

  describe "an editor given as a path" do
    let(:env) { { "PATH" => "", "EDITOR" => File.join(bin, "vim") } }

    its(:argv) { is_expected.to eq([File.join(bin, "vim"), "c.yml"]) }
  end

  describe "nothing set" do
    let(:env) { {} }

    it { expect { invocation }.to raise_error(Dot::Agent::UsageError, /pass --with/) }
  end

  describe "an editor that is not installed" do
    let(:env) { { "PATH" => bin, "EDITOR" => "no-such-editor --flag" } }

    it { expect { invocation }.to raise_error(Dot::Agent::UsageError, /\$EDITOR names "no-such-editor", which is not an executable/) }
  end

  describe "a NUL byte in the editor" do
    let(:env) { { "PATH" => bin, "VISUAL" => "vi\0m" } }

    it { expect { invocation }.to raise_error(Dot::Agent::UsageError, /cannot read \$VISUAL/) }
  end
end
