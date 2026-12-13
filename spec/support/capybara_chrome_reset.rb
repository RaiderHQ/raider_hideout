require "capybara/selenium/driver"
require "capybara/selenium/driver_specializations/chrome_driver"

# Capybara 3.40.0 ends every system spec by clearing browser data with the CDP command
# Storage.clearDataForOrigin and origin "*". Chrome 158 rejects that origin ("invalid argument: * is
# not a valid URL"), so every system spec errors in teardown. This mirrors the upstream fix
# (teamcapybara/capybara#2865, fixed by #2868, merged but not yet released): on that error clear all
# cookies with Network.clearBrowserCookies and the local storage of the page that was open before the
# reset. Delete this file once a Capybara release newer than 3.40.0 is in Gemfile.lock.
module CapybaraChromeWildcardOriginReset
  def reset!
    @origin_before_reset = origin_before_reset if @browser
    super
  ensure
    @origin_before_reset = nil
  end

  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    return unless @origin_before_reset && clear_all_storage?

    super(cmd, origin: @origin_before_reset, storageTypes: "local_storage")
  end

  def origin_before_reset
    origin = Addressable::URI.parse(current_url)&.origin
    origin if origin&.start_with?("http")
  rescue *unhandled_alert_errors
    nil
  end
end

if Gem::Version.new(Capybara::VERSION) <= Gem::Version.new("3.40.0")
  Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeWildcardOriginReset)
end
