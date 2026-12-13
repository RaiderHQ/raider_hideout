require "rails_helper"

# Every system spec relies on Capybara clearing cookies and local storage between examples
# (see spec/support/capybara_chrome_reset.rb for why Chrome 158+ needs help with that).
RSpec.describe "Browser reset between examples", type: :system do
  let(:organization) { create(:organization) }
  let(:user) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "owner") } }

  it "signs the browser out and clears local storage" do
    visit new_session_path
    fill_in "Email", with: user.email_address
    fill_in "Password", with: "password123"
    click_on "Sign in"
    expect(page).to have_current_path(root_path)
    page.execute_script("localStorage.setItem('leftover', 'yes')")

    Capybara.reset_sessions!

    visit root_path
    expect(page).to have_current_path(new_session_path)
    expect(page.evaluate_script("localStorage.getItem('leftover')")).to be_nil
  end
end
