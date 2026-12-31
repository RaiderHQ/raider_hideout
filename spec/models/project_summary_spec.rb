require "rails_helper"

RSpec.describe Project, "build summaries" do
  let(:project) { create(:project) }

  def build(age, passed: 0, failed: 0, duration: nil)
    create(:build, project: project, created_at: age.ago, passed_count: passed, failed_count: failed, duration_ms: duration)
  end

  it "lists builds newest first, up to the limit" do
    old = build(3.days)
    middle = build(2.days)
    new = build(1.day)
    expect(project.recent_builds(2).to_a).to eq([ new, middle ])
    expect(project.latest_build).to eq(new)
    expect(project.recent_builds.to_a).to eq([ new, middle, old ])
  end

  it "averages pass rate and duration over the builds that have one" do
    build(3.days)
    build(2.days, passed: 1, failed: 1, duration: 1000)
    build(1.day, passed: 4, failed: 0, duration: 2001)
    expect(project.average_pass_rate).to eq(75)
    expect(project.average_duration_ms).to eq(1501)
  end

  it "has no averages without data" do
    build(1.day)
    expect([ project.average_pass_rate, project.average_duration_ms ]).to eq([ nil, nil ])
  end
end
