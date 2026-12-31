require "rails_helper"

RSpec.describe NotificationChannel, "keeping the webhook secret" do
  it "leaves text alone when there is no webhook" do
    expect(build(:notification_channel, :email).redact("550 refused")).to eq("550 refused")
  end

  it "masks a stored value that is not a URL" do
    channel = build(:notification_channel, webhook_url: "not a url SECRET99")
    expect(channel.masked_target).to eq("…/ET99")
  end

  it "rejects a value that is not a URL, and any host for an email channel's webhook rules" do
    channel = build(:notification_channel, webhook_url: "https://hooks.slack.com/a b")
    expect(channel).not_to be_valid
    expect(channel.errors[:webhook_url]).to eq([ "must be a Slack incoming webhook URL" ])
  end
end
