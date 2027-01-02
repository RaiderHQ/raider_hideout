require "rails_helper"

# Which re-run and Run tests control each role gets.
RSpec.describe "Build control panels" do
  let(:project) { create(:project) }
  let(:roles) { { viewer: 0, member: 1, admin: 2 } }

  def as(role) = ->(min) { roles.fetch(role) >= roles.fetch(min) }

  def add_token(**attributes)
    CiAccess.create!(project: project, token: "ghp_#{'a' * 36}", token_saved_at: Time.current, **attributes)
    project.reload
  end

  describe Builds::RerunPanel do
    let(:build) do
      create(:build, project: project, status: "failed", provider: "github_actions", repository: "acme/shop",
                     ci_run_key: "github_actions:acme/shop:7", build_key: "github_actions:acme/shop:7:1")
    end

    def panel(role, on: build) = described_class.new(Build.find(on.id), role_at_least: as(role))

    def rerun(at:) = BuildRerun.create!(build: build, user: create(:user), status: "accepted", attempt_before: 1, created_at: at)

    before { create(:run, project: project, build: build) }

    it "offers nothing to viewers, or for a build that did not fail" do
      expect(panel(:viewer).state).to be_nil
      build.update!(status: "passed")
      expect(panel(:admin).state).to be_nil
    end

    it "asks for a token when there is none: admins add it, members ask" do
      expect(panel(:admin).state).to eq(:add_token)
      expect(panel(:member).state).to eq(:ask_admin)
      expect(panel(:member).button?).to be(false)
    end

    it "shows the button with a token, and the pending re-run instead while one is in flight" do
      add_token
      expect(panel(:member).state).to eq(:button)
      expect(panel(:member).button?).to be(true)
      running = rerun(at: 1.minute.ago)
      expect(panel(:member).state).to eq(:pending)
      expect(panel(:member).pending).to eq(running)
    end

    it "lists the five newest re-runs of a GitHub Actions build" do
      made = (1..6).map { |i| rerun(at: (10 - i).hours.ago) }
      expect(panel(:viewer).records).to eq(made.reverse.first(5))
      build.update!(provider: "gitlab_ci")
      expect(panel(:viewer).records).to eq([])
    end
  end

  describe Builds::RunTestsPanel do
    def state(role) = described_class.new(project, role_at_least: as(role)).state

    it "gives viewers nothing and asks for setup until there is a workflow" do
      expect([ state(:viewer), state(:member), state(:admin) ]).to eq([ nil, :ask_admin, :set_up ])
      add_token
      expect([ state(:member), state(:admin) ]).to eq(%i[ask_admin set_up])
    end

    it "shows the button to members once Run tests is set up" do
      add_token(repository: "acme/shop", workflow: "tests.yml", tag_input: "tags")
      expect([ state(:viewer), state(:member), state(:admin) ]).to eq([ nil, :button, :button ])
    end
  end
end
