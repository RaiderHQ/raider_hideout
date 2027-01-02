require "rails_helper"

# The answers people get when something is off, across sign-in, settings and MCP.
RSpec.describe "Refusals and retries", type: :request do
  include ActiveJob::TestHelper

  let(:organization) { create(:organization, name: "Acme") }
  let(:owner) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "owner") } }
  let(:project) { create(:project, organization: organization) }

  it "mails a reset link only to a known address, and says the same either way" do
    user = create(:user)
    expect { post passwords_path, params: { email_address: user.email_address } }
      .to have_enqueued_mail(PasswordsMailer, :reset).with(user)
    known = flash[:notice]
    expect { post passwords_path, params: { email_address: "nobody@example.com" } }.not_to have_enqueued_mail
    expect(response).to redirect_to(new_session_path)
    expect(flash[:notice]).to eq(known)
  end

  it "does not sign in with a wrong password" do
    sign_in(owner, password: "wrong-password")
    expect(response).to redirect_to(new_session_path)
    expect(flash[:alert]).to eq("Try another email address or password.")
    expect(owner.sessions.count).to eq(0)
  end

  it "stops sending verification mails after three in an hour" do
    user = create(:user, :unverified)
    sign_in(user)
    3.times { post verify_email_path }
    expect { post verify_email_path }.not_to have_enqueued_mail
    expect(response).to redirect_to(verify_email_path)
    expect(flash[:alert]).to eq("Too many emails — try again in an hour.")
  end

  it "shows the invalid page when an invitation is withdrawn while it is being accepted" do
    user = create(:user)
    token = Invitation.generate_token
    invitation = create(:invitation, organization: organization, email: user.email_address, token_digest: Invitation.digest(token))
    sign_in(user)
    allow_any_instance_of(Invitation).to receive(:accept!).and_raise(Invitation::NotAcceptable)
    post accept_invitation_path, params: { token: token }
    expect(response).to have_http_status(:not_found)
    expect(invitation.organization.memberships.where(user: user)).to be_empty
  end

  it "answers 404 when someone else finished setup first" do
    allow(Hideout::SetupCode).to receive(:valid?).and_return(true)
    allow_any_instance_of(InstanceSetup).to receive(:save).and_raise(InstanceSetup::AlreadyDone)
    post setup_path, params: { code: "x", instance_setup: { email_address: "a@example.com", password: "password123" } }
    expect(response).to have_http_status(:not_found)
    expect(cookies[:session_id]).to be_blank
  end

  it "keeps the old name when an organization is renamed to nothing" do
    sign_in(owner)
    patch organization_path(organization), params: { organization: { name: "" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(organization.reload.name).to eq("Acme")
  end

  it "keeps the old name when a project is created or a view renamed with nothing" do
    sign_in(owner)
    expect { post projects_path, params: { project: { name: "", organization_id: organization.id } } }.not_to change(Project, :count)
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Name can&#39;t be blank")

    view = create(:saved_view, project: project, user: owner, name: "Mine")
    patch project_saved_view_path(project, view), params: { saved_view: { name: "" } }
    expect(flash[:alert]).to include("Name can't be blank")
    expect(view.reload.name).to eq("Mine")
  end

  it "reports a channel test that crashed without leaking the webhook" do
    channel = create(:notification_channel, project: project)
    allow(DeliverNotificationJob).to receive(:perform_now).and_raise(RuntimeError, "died at #{channel.webhook_url}")
    sign_in(owner)
    post test_project_notification_channel_path(project, channel)
    expect(flash[:alert]).to include("unexpected RuntimeError: died at hooks.slack.com/…/WXYZ")
    expect(channel.notification_deliveries.sole.last_error).not_to include(channel.webhook_url)
  end

  describe "CI access" do
    let(:token) { "ghp_#{'c' * 36}" }

    before { sign_in(owner) }

    it "replaces the token another request saved first" do
      project
      raced = false
      allow_any_instance_of(CiAccess).to receive(:save).and_wrap_original do |save, *args|
        next save.call(*args) if raced

        raced = true
        CiAccess.insert_all!([ { project_id: project.id, token: "old", token_saved_at: Time.current } ])
        raise ActiveRecord::RecordNotUnique, "taken"
      end
      patch project_ci_access_path(project), params: { ci_access: { token: token } }
      expect(response).to redirect_to(project_ci_access_path(project))
      expect(CiAccess.sole.token).to eq(token)
    end

    it "says nothing about the workflow when GitHub is busy asking for it" do
      CiAccess.create!(project: project, token: token, token_saved_at: Time.current,
                       repository: "acme/shop", workflow: "tests.yml", tag_input: "tags")
      stub_request(:get, "https://api.github.com/repos/acme/shop").to_return(status: 200, body: "{}")
      stub_request(:get, %r{/actions/workflows/tests.yml}).to_return(status: 500)
      post test_project_ci_access_path(project)
      expect(CiAccess.sole.check_message)
        .to eq("GitHub accepted the token and can see acme/shop. Re-runs and Run tests also need Actions: Read and write.")
    end
  end

  it "cuts a long failure list of get_build and says how much is shown" do
    build = create(:build, project: project)
    run = create(:run, project: project, build: build)
    60.times { |i| create(:test_result, run: run, status: "failed", failure_message: "m" * 3_000, backtrace: "b" * 3_000) }
    _, plain = PersonalToken.issue!(user: owner, name: "claude", expires_in_days: 30)
    post "/mcp", params: JSON.generate(jsonrpc: "2.0", id: 1, method: "tools/call",
                                       params: { name: "get_build", arguments: { project: project.slug, build_id: build.id.to_s } }),
                 headers: { "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream",
                            "MCP-Protocol-Version" => "2025-06-18", "Authorization" => "Bearer #{plain}" }
    summary, json = response.parsed_body.dig("result", "content").map { _1["text"] }
    shown = JSON.parse(json)["failures"].size
    expect(shown).to be_between(1, 59)
    expect(summary).to match(/showing #{shown} of \d+ failures\z/)
    expect(summary.length + json.length).to be <= 50_000
  end
end
