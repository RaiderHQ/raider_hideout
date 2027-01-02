require "rails_helper"

RSpec.describe "Notification channels", type: :system do
  include ActiveJob::TestHelper

  let(:organization) { create(:organization) }
  let(:member) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "member") } }
  let(:project) { create(:project, organization: organization, name: "Shop") }

  def add_slack(url, name: "#qa")
    visit project_notification_channels_path(project)
    click_on "Add Slack"
    fill_in "notification_channel_name", with: name
    fill_in "notification_channel_webhook_url", with: url
    click_on "Create channel"
  end

  def failing_run
    build_payload(results: [ build_result("status" => "failed", "full_name" => "Checkout pays",
                                          "failure" => { "message" => "boom", "exception_class" => "RuntimeError" }) ])
  end

  before { signed_in_as(member) }

  it "adds a channel, tests it, is told about a failing build, and never shows the webhook again" do
    url, received = webhook_receiver
    add_slack(url)
    expect(page).to have_content("Channel created.")
    expect(page).to have_no_content("SECRETPART")

    click_on "Send test"
    expect(page).to have_content("Test sent to #qa")
    expect(received.pop(timeout: 5).to_json).to include("Shop")

    _, token = ApiToken.issue!(project: project, name: "CI")
    expect(upload_run(token, failing_run).code).to eq("201")
    perform_enqueued_jobs while enqueued_jobs.any? { _1["scheduled_at"].nil? }
    expect(received.pop(timeout: 5).to_json).to include("Checkout pays")
  end

  it "keeps the webhook when the field is left blank, and deletes the channel" do
    url, = webhook_receiver
    add_slack(url)
    click_on "Edit"
    expect(page).to have_field("notification_channel_webhook_url", with: "")
    expect(page.html).not_to include("SECRETPART")
    fill_in "notification_channel_name", with: "#releases"
    click_on "Save channel"
    expect(page).to have_content("Channel updated.")
    expect(NotificationChannel.sole).to have_attributes(name: "#releases", webhook_url: url)

    accept_confirm { click_on "Delete" }
    expect(page).to have_content("Channel deleted.")
    expect(NotificationChannel.count).to eq(0)
  end

  it "says why a webhook is refused and why a test failed" do
    add_slack("https://example.com/not-slack")
    expect(page).to have_content("must be a Slack incoming webhook URL")

    url, = webhook_receiver(status: 404)
    add_slack(url)
    click_on "Send test"
    expect(page).to have_content("Test failed: HTTP 404")
    expect(page).to have_no_content("SECRETPART")
  end

  it "adds an email channel and mails the recipients a test" do
    visit project_notification_channels_path(project)
    click_on "Add Email"
    fill_in "notification_channel_name", with: "Leads"
    fill_in "notification_channel_recipients", with: "Lead@Example.com"
    click_on "Create channel"
    click_on "Send test"
    expect(page).to have_content("Test sent to Leads")
    perform_enqueued_jobs
    expect(ActionMailer::Base.deliveries.map(&:to)).to eq([ [ "lead@example.com" ] ])
  end
end
