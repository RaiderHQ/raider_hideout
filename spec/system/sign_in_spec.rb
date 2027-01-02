require "rails_helper"

RSpec.describe "Signing in", type: :system do
  include ActiveJob::TestHelper

  after do
    Rails.configuration.x.first_run_redirect = false
    FirstRun.reset!
  end

  let(:organization) { create(:organization, name: "Acme") }
  let(:owner) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "owner") } }

  it "refuses a wrong password, then returns to the page first asked for and signs out" do
    project = create(:project, organization: organization, name: "Shop")
    owner
    visit project_path(project)
    expect(page).to have_current_path(new_session_path)

    fill_in "email_address", with: owner.email_address
    fill_in "password", with: "wrong-password"
    click_on "Sign in"
    expect(page).to have_content("Try another email address or password.")

    fill_in "email_address", with: owner.email_address
    fill_in "password", with: "password123"
    click_on "Sign in"
    expect(page).to have_current_path(project_path(project))

    visit account_path
    click_on "Sign out"
    expect(page).to have_current_path(new_session_path)
    visit project_path(project)
    expect(page).to have_current_path(new_session_path)
  end

  it "keeps the sign-in cookie out of reach of page scripts" do
    signed_in_as(owner)
    expect(page.driver.browser.manage.cookie_named("session_id")).to include(http_only: true, same_site: "Lax")
    expect(page.evaluate_script("document.cookie")).not_to include("session_id")
  end

  it "sets up a new server from the setup link, once" do
    Rails.configuration.x.first_run_redirect = true
    FirstRun.reset!
    visit root_path
    expect(page).to have_content("This server isn't set up yet")
    visit setup_path(code: Hideout::SetupCode.current)
    fill_in "instance_setup_email_address", with: "admin@example.com"
    fill_in "instance_setup_password", with: "password123"
    fill_in "instance_setup_password_confirmation", with: "password123"
    fill_in "instance_setup_organization_name", with: "Acme QA"
    fill_in "instance_setup_project_name", with: "Checkout web"
    click_on "Create admin and project"

    expect(page).to have_content("Raider Hideout is ready")
    token = page.text[/RAIDER_TOKEN=(\S+)/, 1]
    expect(upload_run(token, build_payload).code).to eq("201")
    click_on "Open Checkout web"
    expect(page).to have_current_path(project_path(Project.sole))
    signed_out!
    visit setup_path(code: Hideout::SetupCode.current)
    expect(page).to have_no_field("instance_setup_email_address")
  end

  it "signs a new person up, who gets in only after following the mailed link" do
    open_signup!
    owner
    visit new_session_path
    click_on "Create an account"
    fill_in "user_email_address", with: "new@example.com"
    fill_in "user_password", with: "password123"
    fill_in "user_password_confirmation", with: "password123"
    click_on "Sign up"
    expect(page).to have_content("Check your inbox")
    visit root_path
    expect(page).to have_current_path(verify_email_path)

    perform_enqueued_jobs
    ActionMailer::Base.deliveries.clear
    click_on "Resend email"
    expect(page).to have_content("Sent — check your inbox")
    perform_enqueued_jobs
    visit mailed_path(ActionMailer::Base.deliveries.sole)
    expect(page).to have_content("Email verified")
    expect(page).to have_current_path(root_path)
    expect(User.find_by!(email_address: "new@example.com")).to be_verified
  end

  it "lets an invited person create the account and join" do
    owner
    signed_in_as(owner)
    visit organization_memberships_path(organization)
    fill_in "invitation_email", with: "guest@example.com"
    select "admin", from: "invitation_role"
    click_on "Send invitation"
    expect(page).to have_content("guest@example.com")
    perform_enqueued_jobs
    link = mailed_path(ActionMailer::Base.deliveries.last)

    signed_out!
    visit link
    expect(page).to have_content("Join Acme")
    click_on "Create an account as guest@example.com to accept"
    fill_in "user_password", with: "password123"
    fill_in "user_password_confirmation", with: "password123"
    click_on "Sign up"
    expect(page).to have_content("You joined Acme")
    expect(User.find_by!(email_address: "guest@example.com").role_in(organization)).to eq("admin")
  end

  it "shows an existing person the wrong account, then lets the right one accept" do
    invited = create(:user)
    other = create(:user)
    token = Invitation.generate_token
    create(:invitation, organization: organization, email: invited.email_address, token_digest: Invitation.digest(token), invited_by: owner)

    signed_in_as(other)
    visit invitation_acceptance_path(token: token)
    expect(page).to have_content("This invitation is for #{invited.email_address}")
    click_on "Sign out"

    expect(page).to have_current_path(new_session_path)
    visit invitation_acceptance_path(token: token)
    click_on "Sign in as #{invited.email_address} to accept"
    fill_in "email_address", with: invited.email_address
    fill_in "password", with: "password123"
    click_on "Sign in"
    click_on "Accept invitation"
    expect(page).to have_content("You joined Acme")
    expect(invited.role_in(organization)).to eq("member")
  end
end
