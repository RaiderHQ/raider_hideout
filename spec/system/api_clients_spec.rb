require "rails_helper"

# What CI and scripts get from the running server after an upload.
RSpec.describe "API clients", type: :system do
  let(:user) { create(:user) }
  let!(:project) { create(:project, owner: user, name: "Shop") }
  let(:key) { "github_actions:acme/shop:7:1" }
  let(:ci_token) { ApiToken.issue!(project: project, name: "CI").last }
  let(:token) { PersonalToken.issue!(user: user, name: "script", expires_in_days: 30).last }
  let(:base) { "/api/v1/projects/#{project.slug}" }

  before do
    visit new_session_path
    result = build_result("status" => "failed", "full_name" => "Checkout pays",
                          "failure" => { "message" => "card declined", "exception_class" => "PaymentError", "backtrace" => [ "a.rb:1" ] })
    payload = build_payload(results: [ result ])
    payload["run"]["ci"] = { "provider" => "github_actions", "repository" => "acme/shop", "build_id" => "7", "build_key" => key }
    expect(upload_run(ci_token, payload).code).to eq("201")
    perform_enqueued_jobs
    create(:quarantine, test_case: TestCase.sole, reason: "waits on the bank")
  end

  include ActiveJob::TestHelper

  def get(path, with: token)
    answer = http(:get, path, token: with)
    [ answer.code.to_i, JSON.parse(answer.body) ]
  end

  def data(path) = get(path).then { |status, body| status == 200 ? body.fetch("data", body) : raise("#{status} #{body}") }

  it "reads projects, builds, tests, errors, flaky tests and quarantines" do
    build = Build.sole
    test_case = TestCase.sole
    expect(data("/api/v1/projects").map { _1["slug"] }).to eq([ project.slug ])
    expect(data(base)).to include("name" => "Shop", "latest_build" => include("id" => build.id, "status" => "failed"))
    expect(data("#{base}/builds?status=failed").map { _1["id"] }).to eq([ build.id ])
    expect(data("#{base}/builds/latest")["id"]).to eq(build.id)
    expect(data("#{base}/tests?q=status:failed").map { _1["full_name"] }).to eq([ "Checkout pays" ])
    expect(data("#{base}/tests/#{test_case.id}")).to include("quarantined" => true)
    group = data("#{base}/errors").sole
    expect(group).to include("exception_class" => "PaymentError", "affected_tests" => 1)
    expect(data("#{base}/errors/#{group['id']}")["exception_class"]).to eq("PaymentError")
    expect(data("#{base}/flaky")).to eq([])
    expect(data("#{base}/quarantines").map { _1["reason"] }).to eq([ "waits on the bank" ])
  end

  it "answers bad parameters with 400 and unknown things with 404" do
    status, body = get("#{base}/builds?per_page=0")
    expect([ status, body.to_s ]).to match([ 400, /per_page must be an integer from 1 to 100/ ])
    expect(get("#{base}/builds/999999").first).to eq(404)
    expect(get("/api/v1/projects/nope").first).to eq(404)
  end

  it "gives CI the build summary, gate and quarantine list" do
    status, summary = get("/api/v1/builds/summary?build_key=#{key}", with: ci_token)
    expect(status).to eq(200)
    expect(summary.to_s).to include("Checkout pays")
    expect(get("/api/v1/builds/gate?build_key=#{key}", with: ci_token).first).to eq(200)
    expect(get("/api/v1/quarantine", with: ci_token).last["quarantined"].map { _1["test_key"] }).to eq([ TestCase.sole.test_key ])
    expect(get("/api/v1/builds/summary?build_key=unknown", with: ci_token).first).to eq(404)
  end
end
