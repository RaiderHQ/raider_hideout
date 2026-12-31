require "rails_helper"

RSpec.describe Project, "build summaries" do
  let(:project) { create(:project) }

  def build(age, passed: 0, failed: 0, duration: nil)
    create(:build, project: project, created_at: age.ago, passed_count: passed, failed_count: failed, duration_ms: duration)
  end

  it "names the newest build as the latest" do
    new = build(1.day)
    build(3.days)
    expect(project.latest_build).to eq(new)
  end

  it "averages pass rate and duration over the builds that have one" do
    builds = [ build(3.days), build(2.days, passed: 1, failed: 1, duration: 1000), build(1.day, passed: 4, duration: 2001) ]
    expect(project.average_pass_rate(builds)).to eq(75)
    expect(project.average_duration_ms(builds)).to eq(1501)
  end

  it "has no averages without data" do
    builds = [ build(1.day) ]
    expect([ project.average_pass_rate(builds), project.average_duration_ms(builds) ]).to eq([ nil, nil ])
  end
end
