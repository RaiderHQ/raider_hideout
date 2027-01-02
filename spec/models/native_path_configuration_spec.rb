require "rails_helper"

# What the Raider app is told about each page.
RSpec.describe NativePathConfiguration do
  def properties(platform, path)
    described_class.as_json(platform)[:rules].select { |rule| rule[:patterns].any? { Regexp.new(_1).match?(path) } }
                   .map { _1[:properties] }.reduce({}, :merge)
  end

  it "announces the app API version" do
    expect(described_class.as_json("ios")[:settings]).to eq(hideout_app_api: 1)
  end

  it "opens forms as modals and keeps a project called mcp-server a normal page" do
    expect(properties("ios", "/projects/new")).to include(context: "modal", pull_to_refresh_enabled: false)
    expect(properties("ios", "/session/new")).to include(context: "modal", modal_dismiss_gesture_enabled: false)
    expect(properties("ios", "/passwords/edit?token=x")).to include(context: "modal")
    expect(properties("ios", "/projects/mcp-server")).to eq(context: "default", pull_to_refresh_enabled: true)
    expect(properties("ios", "/api/v1/runs")).to include(presentation: "none")
    expect(properties("ios", "/projects")).to include(presentation: "clear_all")
  end

  it "spells out pull to refresh for Android, where it is off by default" do
    expect(properties("android", "/projects")).to include(pull_to_refresh_enabled: true)
    expect(properties("android", "/attachments/4")).to include(view_controller: "attachment", pull_to_refresh_enabled: false)
    expect(properties("ios", "/attachments/4")).to include(pull_to_refresh_enabled: true)
  end

  it "refuses another platform" do
    expect { described_class.as_json("web") }.to raise_error(ArgumentError, "unknown platform")
  end
end
