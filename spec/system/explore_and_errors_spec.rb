require "rails_helper"

RSpec.describe "Errors and saved searches", type: :system do
  let(:organization) { create(:organization) }
  let(:member) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "member") } }
  let(:project) { create(:project, organization: organization, name: "Shop") }

  def upload(name, message, branch: "main")
    _, token = ApiToken.issue!(project: project, name: "CI #{SecureRandom.hex(3)}")
    result = build_result("status" => "failed", "full_name" => name, "identifier" => name,
                          "failure" => { "message" => message, "exception_class" => "#{name}Error", "backtrace" => [ "a.rb:1" ] })
    payload = build_payload(results: [ result ])
    payload["run"]["git"]["branch"] = branch
    payload["run"]["ci"] = { "build_key" => SecureRandom.hex(4) }
    expect(upload_run(token, payload).code).to eq("201")
  end

  before { signed_in_as(member) }

  it "groups failures, filters them by branch and opens one" do
    upload("Checkout", "card declined")
    upload("Login", "wrong page", branch: "feature")
    visit project_errors_path(project)
    expect(page).to have_css("[data-testid=error-row]", count: 2)
    select "feature", from: "branch"
    expect(page).to have_css("[data-testid=error-row]", count: 1, text: "LoginError")
    select "Last 7 days", from: "window"
    expect(page).to have_current_path(/window=7/)
    click_on "LoginError"
    expect(page).to have_css("[data-testid=sample-message]", text: "wrong page")
    expect(page).to have_css("[data-testid=sample-backtrace]", text: "a.rb:1")
    expect(page).to have_css("[data-testid=affected-tests]", text: "Login")
    expect(page).to have_css("[data-testid=recent-builds] li", count: 1)
  end

  it "saves a search, shares it, renames it and deletes it" do
    upload("Checkout", "card declined")
    visit project_explore_path(project, q: "status:failed")
    within("[data-testid=save-view]") do
      fill_in "new_view_saved_view_name", with: "Broken"
      check "new_view_saved_view_shared"
      click_on "Save view"
    end
    expect(page).to have_content("View saved.")
    expect(SavedView.sole).to have_attributes(name: "Broken", shared: true, query: "status:failed")

    fill_in "edit_view_saved_view_name", with: "Still broken"
    uncheck "edit_view_saved_view_shared"
    click_on "Save", exact: true
    expect(page).to have_content("View updated.")
    expect(SavedView.sole).to have_attributes(name: "Still broken", shared: false)

    click_on "Delete view"
    expect(page).to have_content("View deleted.")
    expect(SavedView.count).to eq(0)
  end
end
