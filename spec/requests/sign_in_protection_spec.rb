require "rails_helper"

# What stands between a stranger, or an unproven address, and an account.
RSpec.describe "Sign-in protection", type: :request do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }

  it "refuses the 11th sign-in attempt in 3 minutes, even with the right password" do
    10.times { sign_in(user, password: "wrong-password") }
    expect(flash[:alert]).to eq("Try another email address or password.")
    sign_in(user)
    expect(response).to redirect_to(new_session_path)
    expect(flash[:alert]).to eq("Try again later.")
    expect(user.sessions.count).to eq(0)
  end

  it "stops sending reset mail after 10 requests in 3 minutes" do
    expect { 11.times { post passwords_path, params: { email_address: user.email_address } } }
      .to have_enqueued_mail(PasswordsMailer, :reset).exactly(10).times
    expect(response).to redirect_to(new_password_path)
    expect(flash[:alert]).to eq("Try again later.")
  end

  it "does not let an unverified user submit a form" do
    unverified = create(:user, :unverified)
    sign_in(unverified)
    expect { post organizations_path, params: { organization: { name: "Acme" } } }.not_to change(Organization, :count)
    expect(response).to redirect_to(verify_email_path)
  end

  it "saves a pasted GitHub token without the surrounding spaces" do
    project = create(:project, owner: user)
    sign_in(user)
    token = "ghp_#{'e' * 36}"
    patch project_ci_access_path(project), params: { ci_access: { token: "  #{token}\n" } }
    expect(CiAccess.sole.token).to eq(token)
  end
end
