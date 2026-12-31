require "rails_helper"

# Tokens and keys as people handle them: shown once, usable, then gone.
RSpec.describe "Secrets", type: :system do
  let(:organization) { create(:organization) }
  let(:owner) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "owner") } }
  let(:project) { create(:project, organization: organization, name: "Shop") }

  before { signed_in_as(owner) }

  it "shows a CI upload token once, and revoking it stops uploads" do
    visit project_api_tokens_path(project)
    fill_in "api_token_name", with: "GitHub Actions"
    click_on "Create token"
    expect(page).to have_content("Token created")
    token = page.text[/rdr_[A-Za-z0-9_-]+/]
    expect(upload_run(token, build_payload).code).to eq("201")

    click_on "Back to tokens"
    expect(page).to have_button("Revoke")
    expect(page.html).not_to include(token)
    accept_confirm { click_on "Revoke" }
    expect(page).to have_content("No tokens yet.")
    expect(upload_run(token, build_payload).code).to eq("401")
  end

  it "keeps the GitHub token write-only, tests it against GitHub and removes it" do
    secret = "ghp_#{'d' * 36}"
    create(:build, project: project, provider: "github_actions", repository: "acme/shop", ci_run_key: "github_actions:acme/shop:7")
    github = stub_request(:get, "https://api.github.com/repos/acme/shop")
             .with(headers: { "Authorization" => "Bearer #{secret}" }).to_return(status: 401)

    visit project_ci_access_path(project)
    fill_in "ci_access_token", with: secret
    click_on "Save token"
    expect(page).to have_content("Token saved.")
    expect(page.html).not_to include(secret)
    raw = CiAccess.connection.select_value("SELECT token FROM ci_accesses")
    expect(raw).not_to include(secret)

    click_on "Test connection"
    expect(page).to have_css("[data-testid=ci-check]", text: "GitHub rejected the token. Replace it in CI access.")
    expect(github).to have_been_requested
    accept_confirm { click_on "Remove token" }
    expect(page).to have_content("Token removed.")
    expect(CiAccess.count).to eq(0)
  end

  it "shows a personal token once, and it reads only what its owner may see" do
    create(:project, name: "Someone else's")
    project
    visit personal_tokens_path
    fill_in "personal_token_name", with: "script"
    click_on "Create token"
    expect(page).to have_content(/rdp_\w/)
    token = page.text[/rdp_[A-Za-z0-9_-]+/]
    expect(token).to be_present
    answer = http(:get, "/api/v1/projects", token: token)
    expect(JSON.parse(answer.body)["data"].map { _1["name"] }).to eq([ "Shop" ])
    visit personal_tokens_path
    expect(page.html).not_to include(token)
  end
end
