require "rails_helper"

# Secrets must stop the boot with a message, never carry on with half-written keys.
RSpec.describe Hideout::Secrets, "when the disk fails" do
  let(:root) { Pathname(Dir.mktmpdir) }
  let(:file) { root.join("storage/hideout-secrets.yml") }

  after { FileUtils.remove_entry(root) }

  def load = described_class.load!(env: {}, root: root.to_s, rails_env: "production", err: StringIO.new)

  it "stops on a marker file that is not YAML" do
    file.dirname.mkpath
    File.write("#{file}.unconfirmed", "generated: [")
    expect { load }.to raise_error(described_class::Unreadable, /\A\[hideout\] cannot read #{Regexp.escape(file.to_s)}\.unconfirmed: /)
    expect(file).not_to exist
  end

  it "stops when the secrets cannot be put in place and leaves no temporary file with keys behind" do
    allow(File).to receive(:rename).and_raise(Errno::ENOSPC)
    expect { load }.to raise_error(described_class::Unreadable, /cannot write secrets file .*No space left/)
    expect(Dir.glob("#{file.dirname}/*.tmp")).to eq([])
    expect(file).not_to exist
  end
end
