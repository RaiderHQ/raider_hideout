require "rails_helper"

# Every system spec relies on Capybara clearing cookies and local storage between examples
# (see spec/support/capybara_chrome_reset.rb for why Chrome 158+ needs help with that).
RSpec.describe "Browser reset between examples", type: :system do
  let(:organization) { create(:organization) }
  let(:user) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "owner") } }

  def sign_in_and_store_something
    visit new_session_path
    fill_in "Email", with: user.email_address
    fill_in "Password", with: "password123"
    click_on "Sign in"
    expect(page).to have_current_path(root_path)
    page.execute_script("localStorage.setItem('leftover', 'yes')")
  end

  def expect_signed_out_with_empty_storage
    visit root_path
    expect(page).to have_current_path(new_session_path)
    expect(page.evaluate_script("localStorage.getItem('leftover')")).to be_nil
  end

  it "signs the browser out and clears local storage" do
    sign_in_and_store_something

    Capybara.reset_sessions!

    expect_signed_out_with_empty_storage
  end

  it "still clears both when Chrome rejects the wildcard origin" do
    sign_in_and_store_something
    driver = page.driver
    allow(driver).to receive(:execute_cdp).and_call_original
    allow(driver).to receive(:execute_cdp)
      .with("Storage.clearDataForOrigin", hash_including(origin: "*"))
      .and_raise(Selenium::WebDriver::Error::InvalidArgumentError, "invalid argument: * is not a valid URL")

    Capybara.reset_sessions!

    expect(driver).to have_received(:execute_cdp).with("Network.clearBrowserCookies")
    expect(driver).to have_received(:execute_cdp)
      .with("Storage.clearDataForOrigin", origin: Capybara.current_session.server.base_url, storageTypes: "local_storage")
    expect_signed_out_with_empty_storage
  end
end
