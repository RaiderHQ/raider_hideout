require "rails_helper"

# A re-run's upload can be the one that completes the first attempt (a crashed shard sent again).
RSpec.describe FlakinessJob, "when a re-run completes the first attempt" do
  include ActiveJob::TestHelper

  let(:project) { create(:project) }
  let(:build) { create(:build, project: project, ci_run_key: "github_actions:acme/shop:7", gate_attempt: nil) }

  def run(attempt, analyzed:)
    create(:run, project: project, build: build, attempt: attempt, flakiness_analyzed_at: (Time.current if analyzed))
  end

  it "notifies for the first attempt as well" do
    run(1, analyzed: true)
    second = run(2, analyzed: false)
    described_class.perform_now(second.id)
    expect(NotifyBuildJob).to have_been_enqueued.with(build.id, 1)
    expect(second.reload.flakiness_analyzed_at).to be_present
  end

  it "waits when the first attempt is still being analysed" do
    run(1, analyzed: false)
    described_class.perform_now(run(2, analyzed: false).id)
    expect(NotifyBuildJob).not_to have_been_enqueued.with(build.id, 1)
  end
end
