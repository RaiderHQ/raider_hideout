require "rails_helper"

RSpec.describe Projects::RunTests, "when the answer is unexpected" do
  let(:organization) { create(:organization) }
  let(:project) { create(:project, organization: organization) }
  let(:user) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "member") } }
  let(:dispatches) { %r{api\.github\.com/.*/dispatches} }

  before do
    CiAccess.create!(project: project, token: "ghp_#{'a' * 36}", token_saved_at: Time.current,
                     repository: "acme/shop", workflow: "tests.yml", tag_input: "tags")
  end

  def call = described_class.call(project: project, user: user, ref: "main", tags: nil)

  it "records a redirect as failed, so the person may try again" do
    stub_request(:post, dispatches).to_return(status: 302)
    outcome = call
    expect(outcome.ok).to be(false)
    expect(outcome.request.reload).to have_attributes(status: "failed", http_status: 302)
  end

  it "does not leave the request pending when sending it blows up" do
    allow_any_instance_of(Github::Client).to receive(:dispatch_workflow).and_raise(IOError, "broken pipe")
    expect { call }.to raise_error(IOError, "broken pipe")
    expect(RunRequest.sole).to have_attributes(status: "failed", message: nil)
  end
end
