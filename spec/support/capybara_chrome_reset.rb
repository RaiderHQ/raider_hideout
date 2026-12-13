require "capybara/selenium/driver"
require "capybara/selenium/driver_specializations/chrome_driver"

# Capybara 3.40.0 ends every system spec by clearing browser data with the CDP command
# Storage.clearDataForOrigin and origin "*". Chrome 158 rejects that origin ("invalid argument: * is
# not a valid URL"), so every system spec errors in teardown. This is Capybara 3.40.0's
# ChromeDriver#reset! with the upstream fix (teamcapybara/capybara#2865, fixed by #2868, merged but not
# yet released): read the page's origin before leaving it, and if Chrome rejects "*", clear all cookies
# with Network.clearBrowserCookies and the local storage of that origin.
# Delete this file once a Capybara release newer than 3.40.0 is in Gemfile.lock.
module CapybaraChromeWildcardOriginReset
  def reset!
    # Use instance variable directly so we avoid starting the browser just to reset the session
    return unless @browser

    switch_to_window(window_handles.first)
    window_handles.slice(1..).each { |win| close_window(win) }
    return Capybara::Selenium::Driver.instance_method(:reset!).bind_call(self) if chromedriver_version < 73

    timer = Capybara::Helpers.timer(expire_in: 10)
    begin
      origin = current_origin
      clear_storage unless uniform_storage_clear?
      @browser.navigate.to("about:blank")
      wait_for_empty_page(timer)
    rescue *unhandled_alert_errors
      accept_unhandled_reset_alert
      retry
    end

    clear_browser_data(origin)
  end

  private

  def clear_browser_data(origin)
    execute_cdp("Storage.clearDataForOrigin", origin: "*", storageTypes: storage_types_to_clear)
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    # Chrome 158+ rejects the "*" origin, so clear all cookies and the storage of the page being reset
    execute_cdp("Network.clearBrowserCookies")
    return unless origin && clear_all_storage?

    execute_cdp("Storage.clearDataForOrigin", origin: origin, storageTypes: "local_storage")
  end

  def current_origin
    origin = Addressable::URI.parse(current_url)&.origin
    origin if origin&.start_with?("http")
  end
end

if Gem::Version.new(Capybara::VERSION) <= Gem::Version.new("3.40.0")
  Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeWildcardOriginReset)
end
