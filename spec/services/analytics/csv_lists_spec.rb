require "rails_helper"

RSpec.describe Analytics::Csv, "slowest and file lists" do
  let(:project) { create(:project) }
  let(:test_case) { create(:test_case, project: project, full_name: "Checkout pays", file_path: "spec/pay_spec.rb") }

  before do
    build = create(:build, project: project, created_at: 1.day.ago)
    analytics_result(build: build, test_case: test_case, status: "passed", duration: 100)
    analytics_result(build: build, test_case: test_case, status: "failed", duration: 300)
  end

  def table(list)
    CSV.parse(described_class.new(project, analytics_filter(project: project), list: list,
                                  test_url: ->(kase) { "http://x.test/t/#{kase.id}" }).to_csv)
  end

  it "writes average, longest, runs and total time for the slowest tests" do
    expect(table("slowest").drop(1))
      .to eq([ [ test_case.id.to_s, "Checkout pays", "spec/pay_spec.rb", "200", "300", "2", "400", "http://x.test/t/#{test_case.id}" ] ])
  end

  it "writes one row per spec file" do
    header, row = table("files")
    expect(header).to eq(%w[file tests executed failures failure_rate total_duration_ms])
    expect(row.values_at(0, 1, 2, 3, 5)).to eq([ "spec/pay_spec.rb", "1", "2", "1", "400" ])
    expect(row[4].to_f).to eq(50.0)
  end
end
