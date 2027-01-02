require "rails_helper"

RSpec.describe "Organizations and members", type: :system do
  include ActiveJob::TestHelper

  let(:owner) { create(:user) }

  before { signed_in_as(owner) }

  def row(user) = find("tr", text: user.email_address)

  it "creates, renames and deletes an organization, with its projects" do
    visit organizations_path
    click_on "New organization"
    fill_in "organization_name", with: "Acme"
    click_on "Create organization"
    expect(page).to have_content("Organization created.")

    click_on "New project"
    fill_in "project_name", with: "Shop"
    click_on "Create project"
    expect(page).to have_current_path(project_path("shop"))

    visit organization_path("acme")
    expect(page).to have_content("Shop")
    click_on "Settings"
    fill_in "organization_name", with: "Acme QA"
    click_on "Save"
    expect(page).to have_content("Organization renamed.")

    click_on "Settings"
    fill_in "confirm_name", with: "acme"
    click_on "Delete organization"
    expect(page).to have_content("Type the organization name to confirm deletion")
    fill_in "confirm_name", with: "Acme QA"
    click_on "Delete organization"
    expect(page).to have_content("Organization deleted.")
    expect(Project.count).to eq(0)
  end

  it "changes a member's role, removes them and keeps the last owner" do
    organization = create(:organization, name: "Acme")
    create(:membership, organization: organization, user: owner, role: "owner")
    other = create(:user)
    create(:membership, organization: organization, user: other, role: "member")

    visit organization_memberships_path(organization)
    within(row(other)) do
      find("select[aria-label='Role for #{other.email_address}']").find(:option, "admin").select_option
      click_on "Update"
    end
    expect(page).to have_css("select[aria-label='Role for #{other.email_address}'] option[selected]", text: "admin")
    expect(other.role_in(organization)).to eq("admin")

    accept_confirm { within(row(other)) { click_on "Remove" } }
    expect(page).to have_no_css("tr", text: other.email_address)
    expect(other.role_in(organization)).to be_nil

    accept_confirm { within(row(owner)) { click_on "Leave" } }
    expect(page).to have_content(/last owner|at least one owner/i)
    expect(owner.role_in(organization)).to eq("owner")
  end

  it "resends and revokes an invitation" do
    organization = create(:organization, name: "Acme")
    create(:membership, organization: organization, user: owner, role: "owner")
    visit organization_memberships_path(organization)
    fill_in "invitation_email", with: "guest@example.com"
    click_on "Send invitation"
    expect(page).to have_button("Resend")
    first_digest = Invitation.sole.token_digest

    click_on "Resend"
    # Not just "sent": the message of the first invitation is still on the page.
    expect(page).to have_content("Invitation resent to guest@example.com.")
    expect(Invitation.sole.token_digest).not_to eq(first_digest)

    accept_confirm { click_on "Revoke" }
    expect(page).to have_no_button("Resend")
    expect(Invitation.pending).to be_empty
  end

  it "shows the link to copy on a server without mail" do
    mail_disabled!
    organization = create(:organization, name: "Acme")
    create(:membership, organization: organization, user: owner, role: "owner")
    visit organization_memberships_path(organization)
    fill_in "invitation_email", with: "guest@example.com"
    click_on "Send invitation"
    expect(page).to have_content("This server sends no email.")
    link = page.text[%r{https?://\S+/invitations/accept\S+}]
    signed_out!
    visit URI.parse(link).request_uri
    expect(page).to have_content("Join Acme")
  end

  it "deletes a project" do
    organization = create(:organization)
    create(:membership, organization: organization, user: owner, role: "admin")
    project = create(:project, organization: organization, name: "Old shop")
    visit project_path(project)
    accept_confirm { click_on "Delete project" }
    expect(page).to have_content("Project deleted.")
    expect(Project.exists?(project.id)).to be(false)
  end
end
