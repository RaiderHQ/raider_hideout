require "rails_helper"

# How the API finds a build by the key CI knows.
RSpec.describe Builds::RunKey, ".find_build" do
  let(:project) { create(:project) }
  let(:run_key) { "github_actions:acme/shop:7" }

  it "finds a build by its own key, with that key's attempt" do
    merged = create(:build, project: project, build_key: "#{run_key}:2", ci_run_key: run_key)
    expect(described_class.find_build(project, "#{run_key}:2")).to eq([ merged, 2 ])
  end

  it "treats a build from before merging as its only attempt" do
    old = create(:build, project: project, build_key: "#{run_key}:3", ci_run_key: nil)
    expect(described_class.find_build(project, "#{run_key}:3")).to eq([ old, 1 ])
  end

  it "finds the merged build for another attempt of the same run" do
    merged = create(:build, project: project, build_key: "#{run_key}:1", ci_run_key: run_key)
    expect(described_class.find_build(project, "#{run_key}:4")).to eq([ merged, 4 ])
  end

  it "finds nothing for unknown, oversized or foreign keys" do
    create(:build, build_key: "nightly")
    expect(described_class.find_build(project, "nightly")).to be_nil
    expect(described_class.find_build(project, "#{run_key}:1")).to be_nil
    expect(described_class.find_build(project, "x" * 513)).to be_nil
    expect(described_class.find_build(project, nil)).to be_nil
  end
end
