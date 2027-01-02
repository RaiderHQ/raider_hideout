require "rails_helper"

RSpec.describe "Resetting a password", type: :system do
  include ActiveJob::TestHelper

  let!(:user) { create(:user) }

  def ask_for_link(email)
    visit new_session_path
    click_on "Forgot password?"
    # Both pages have an email field: wait, or the address goes into the page being left.
    expect(page).to have_current_path(new_password_path)
    fill_in "email_address", with: email
    click_on "Email reset instructions"
    expect(page).to have_content("Password reset instructions sent (if user with that email address exists).")
    perform_enqueued_jobs
  end

  def set_password(password, confirmation = password)
    fill_in "password", with: password
    fill_in "password_confirmation", with: confirmation
    click_on "Save"
  end

  it "changes the password through the mailed link and ends the old sessions" do
    old_session = user.sessions.create!
    ask_for_link(user.email_address)
    visit mailed_path(ActionMailer::Base.deliveries.sole)

    set_password("brand-new-pass", "something-else")
    expect(page).to have_content("Passwords did not match.")
    set_password("brand-new-pass")
    expect(page).to have_content("Password has been reset.")
    expect(Session.exists?(old_session.id)).to be(false)

    sign_in_with(user.email_address, "password123")
    expect(page).to have_content("Try another email address or password.")
    sign_in_with(user.email_address, "brand-new-pass")
    expect(page).to have_current_path(root_path)
  end

  it "says the same for an unknown address and mails nothing" do
    expect { ask_for_link("nobody@example.com") }.not_to change { ActionMailer::Base.deliveries.size }
  end

  it "refuses a link that is wrong or already used" do
    visit edit_password_path(token: "forged")
    expect(page).to have_content("Password reset link is invalid or has expired.")
    link = edit_password_path(token: user.password_reset_token)
    visit link
    set_password("brand-new-pass")
    expect(page).to have_content("Password has been reset.")
    visit link
    expect(page).to have_content("Password reset link is invalid or has expired.")
    expect(page).to have_current_path(new_password_path)
  end

  it "works on a server without mail through the link the command prints" do
    mail_disabled!
    visit new_session_path
    expect(page).to have_no_link("Forgot password?")
    link = edit_password_path(token: user.password_reset_token)
    visit link
    set_password("brand-new-pass")
    sign_in_with(user.email_address, "brand-new-pass")
    expect(page).to have_current_path(root_path)
  end
end
