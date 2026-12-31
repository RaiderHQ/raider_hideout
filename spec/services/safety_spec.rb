require "rails_helper"

RSpec.describe "Cleaning up without doing harm" do
  it "deletes no unused test case or error group on a retention dry run" do
    test_case = create(:test_case, created_at: 100.days.ago)
    group = create(:error_group, last_seen_at: 100.days.ago)
    report = Retention::Purge.new(pause: 0).call(dry_run: true)
    expect(report).to have_attributes(test_cases: 1, error_groups: 1)
    expect([ TestCase.exists?(test_case.id), ErrorGroup.exists?(group.id) ]).to eq([ true, true ])
  end

  it "hides the webhook before cutting a long error, so no part of it is left" do
    channel = build(:notification_channel)
    # The webhook starts just before the cut.
    body = "#{'x' * (Notifications::HttpPost::MAX_DETAIL - 45)} #{channel.webhook_url}"
    error = Notifications::PermanentError.new("HTTP 404", body: body)
    message = Notifications::HttpPost.sanitized(error, channel).message
    expect(message).to include("hooks.slack.com/…/WXYZ")
    expect(message).not_to include("/services/")
  end

  it "leaves no restored file behind when the unpacked backup is not a database" do
    Dir.mktmpdir do |dir|
      backup = Backup.new(dir: dir, db_config: instance_double(ActiveRecord::DatabaseConfigurations::HashConfig,
                                                              adapter: "sqlite3", database: "#{dir}/live.sqlite3"))
      file = "#{dir}/raider-20261019-023000.sqlite3.gz"
      Zlib::GzipWriter.open(file) { |gz| gz.write("not a database " * 100) }
      expect { backup.restore(file) }.to raise_error(Backup::Failed, /not a valid backup/)
      expect(Dir.children(dir)).to eq([ File.basename(file) ])
    end
  end
end
