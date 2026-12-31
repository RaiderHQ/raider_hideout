require "rails_helper"

# Two shards of one build upload at once: the loser must join the winner's build, not fail.
RSpec.describe Ingest, "when another upload creates the build first" do
  let(:project) { create(:project) }

  def payload(ci) = build_payload.tap { |data| data["run"]["ci"] = ci }

  def ingest(data) = described_class.call(project: project, payload: data.to_json, files: {}).run

  # The first look misses, as it would had the other upload not committed yet.
  def miss_first_lookup
    missed = false
    allow(project.builds).to receive(:find_by).and_wrap_original do |original, *args|
      next original.call(*args) if missed

      missed = true
      nil
    end
  end

  it "joins the build with the same build key" do
    winner = create(:build, project: project, build_key: "nightly-4")
    miss_first_lookup
    allow(project.builds).to receive(:create_or_find_by!).and_wrap_original do
      project.builds.create!(build_key: "nightly-4")
    end
    expect(ingest(payload("build_key" => "nightly-4")).build).to eq(winner)
    expect(project.builds.count).to eq(1)
  end

  it "joins the build when the database refused the insert for its build key" do
    winner = create(:build, project: project, build_key: "nightly-4")
    allow(project.builds).to receive(:create_or_find_by!).and_raise(ActiveRecord::RecordNotFound)
    ci = { "provider" => "github_actions", "repository" => "acme/shop", "build_id" => "7", "build_key" => "nightly-4" }
    expect(ingest(payload(ci)).build).to eq(winner)
    expect(project.builds.count).to eq(1)
  end
end
