require "rails_helper"

# The read side shared by the personal-token API and the MCP tools, without HTTP around it.
RSpec.describe Api::V1::Public::Reader do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.parse("2026-10-28 12:00:00") }
  let(:user) { create(:user) }
  let(:project) { create(:project, owner: user, name: "Shop") }
  let(:reader) { described_class.new(user: user, base_url: "hideout.test", now: now) }

  around { |example| travel_to(now) { example.run } }

  def build(at:, branch: "main", status: "passed", into: project)
    create(:build, project: into, branch: branch, status: status, created_at: at)
  end

  def invalid(&)
    yield
    raise "expected InvalidParams"
  rescue described_class::InvalidParams => e
    e.details
  end

  describe "paging" do
    before { 3.times { |i| create(:project, owner: user, name: "P#{i}") } }

    it "cuts the list into pages and names the next one" do
      first = reader.projects("per_page" => "2")
      expect(first[:meta]).to eq(page: 1, per_page: 2, total: 3, next_page: 2)
      last = reader.projects(page: 2, per_page: 2)
      expect(last[:meta]).to eq(page: 2, per_page: 2, total: 3, next_page: nil)
      expect(first[:data].size).to eq(2)
      expect((first[:data] + last[:data]).map { _1[:name] }).to eq(%w[P0 P1 P2])
      expect(reader.projects(per_page: 3)[:meta][:next_page]).to be_nil
    end

    it "uses 50 per page when nothing or an empty value is given" do
      expect(reader.projects(page: "", per_page: nil)[:meta]).to include(page: 1, per_page: 50, next_page: nil)
    end

    it "names every bad page parameter" do
      expect(invalid { reader.projects(page: "0", per_page: "101") })
        .to eq([ "page must be an integer of at least 1", "per_page must be an integer from 1 to 100" ])
      expect(invalid { reader.projects(page: "2x") }).to eq([ "page must be an integer of at least 1" ])
      expect(invalid { reader.projects(per_page: "0") }).to eq([ "per_page must be an integer from 1 to 100" ])
    end

    it "is checked by every list" do
      shop = project
      %i[builds test_cases error_groups flaky_tests quarantines].each do |list|
        expect(invalid { reader.public_send(list, shop.slug, page: "-1") }).to eq([ "page must be an integer of at least 1" ]), list.to_s
      end
    end
  end

  describe "projects" do
    it "puts the newest build first and projects without builds last, and hides other people's" do
      quiet = create(:project, owner: user, name: "Aaa quiet")
      old = create(:project, owner: user, name: "Old")
      build(at: 2.days.ago, into: old)
      build(at: 1.hour.ago)
      create(:project, name: "Someone else's")
      expect(reader.projects[:data].map { _1[:name] }).to eq([ "Shop", "Old", quiet.name ])
    end

    it "shows one project with links on the given host" do
      build(at: 1.hour.ago)
      detail = reader.project(project.slug)
      expect(detail).to include(slug: project.slug, name: "Shop", url: "http://hideout.test/projects/#{project.slug}")
      expect(detail[:health]).to include(builds: 1)
    end

    it "does not find another organization's project" do
      other = create(:project)
      expect { reader.project(other.slug) }
        .to raise_error(described_class::NotFound, "No project '#{other.slug}'. Call list_projects for the slugs you can see.")
    end
  end

  describe "builds" do
    let!(:old) { build(at: 40.days.ago) }
    let!(:failed) { build(at: 2.days.ago, status: "failed") }
    let!(:feature) { build(at: 1.day.ago, branch: "feature") }

    def ids(params = {}) = reader.builds(project.slug, params)[:data].map { _1[:id] }

    it "lists newest first and filters by branch, status and age" do
      expect(ids).to eq([ feature.id, failed.id, old.id ])
      expect(ids(branch: "feature")).to eq([ feature.id ])
      expect(ids(status: "failed")).to eq([ failed.id ])
      expect(ids(since: "7d")).to eq([ feature.id, failed.id ])
      expect(reader.builds(project.slug, since: "7d")[:meta][:total]).to eq(2)
    end

    it "refuses an unknown status or range" do
      expect(invalid { ids(status: "green", since: "1y") })
        .to eq([ "status must be one of passed, failed, incomplete", "since must be one of 24h, 7d, 30d, 90d" ])
    end

    it "shows one build by id, or the latest of a branch" do
      expect(reader.build(project.slug, old.id)[:id]).to eq(old.id)
      expect(reader.build(project.slug, "latest")[:id]).to eq(failed.id)
      expect(reader.build(project.slug, "latest", "branch" => "feature")[:id]).to eq(feature.id)
    end

    it "says what is missing or wrong about a build" do
      expect { reader.build(project.slug, "latest", branch: "nope") }
        .to raise_error(described_class::NotFound, "No builds on branch 'nope' in project '#{project.slug}'.")
      expect { reader.build(project.slug, build(at: now, into: create(:project)).id) }
        .to raise_error(described_class::NotFound, /\ANo build \d+ in project/)
      expect(invalid { reader.build(project.slug, "#{old.id}abc") }).to eq([ %(build_id must be an integer or "latest") ])
    end
  end

  describe "tests, errors, flaky tests and quarantines" do
    let(:test_case) { create(:test_case, project: project, full_name: "Checkout pays") }
    let(:other_case) { create(:test_case, project: project, full_name: "Login works") }
    let(:group) { create(:error_group, project: project, exception_class: "Timeout", last_seen_at: 1.day.ago) }

    def result(kase, status:, at: 1.day.ago, group: nil, branch: "main")
      run = create(:run, project: project, branch: branch, created_at: at)
      create(:test_result, run: run, test_case: kase, status: status, error_group: group)
    end

    before do
      result(test_case, status: "failed", group: group)
      result(other_case, status: "passed")
    end

    it "searches tests with Explore syntax and hands back the query and notices" do
      create(:quarantine, test_case: test_case)
      found = reader.test_cases(project.slug, q: "status:failed bogus:1")
      expect(found[:data].map { [ _1[:full_name], _1[:quarantined], _1[:failures] ] }).to eq([ [ "Checkout pays", true, 1 ] ])
      expect(found[:meta][:query]).to include("status:failed")
      expect(found[:meta][:notices]).not_to be_empty
      expect(reader.test_cases(project.slug)[:meta][:total]).to eq(2)
    end

    it "shows one test with its active quarantine" do
      create(:quarantine, test_case: test_case, reason: "waits on mail")
      detail = reader.test_case(project.slug, test_case.id.to_s)
      expect(detail).to include(full_name: "Checkout pays", quarantined: true, last_status: "failed")
      expect(detail[:quarantine]).to include(reason: "waits on mail")
      expect(detail[:results].map { _1[:status] }).to eq([ "failed" ])
    end

    it "does not read a loose or foreign id as a test or error group" do
      foreign = create(:test_case)
      expect { reader.test_case(project.slug, "#{test_case.id}abc") }
        .to raise_error(described_class::NotFound, "No test #{test_case.id}abc in project '#{project.slug}'.")
      expect { reader.test_case(project.slug, foreign.id) }.to raise_error(described_class::NotFound)
      expect { reader.error_group(project.slug, "#{group.id}abc") }
        .to raise_error(described_class::NotFound, "No error group #{group.id}abc in project '#{project.slug}'.")
      expect { reader.error_group(project.slug, create(:error_group).id) }.to raise_error(described_class::NotFound)
    end

    it "lists error groups seen in the range and counts the tests failing in it" do
      stale = create(:error_group, project: project, exception_class: "Stale", last_seen_at: 40.days.ago)
      result(other_case, status: "failed", group: group, at: 20.days.ago)
      month = reader.error_groups(project.slug)
      expect(month[:data].map { [ _1[:exception_class], _1[:affected_tests] ] }).to eq([ [ "Timeout", 2 ] ])
      expect(reader.error_groups(project.slug, since: "7d")[:data].map { _1[:affected_tests] }).to eq([ 1 ])
      expect(reader.error_groups(project.slug, since: "90d")[:data].map { _1[:id] }).to eq([ group.id, stale.id ])
      expect(reader.error_group(project.slug, group.id)).to include(exception_class: "Timeout", affected_tests: 2)
      expect(invalid { reader.error_groups(project.slug, since: "1y") }).to eq([ "since must be one of 24h, 7d, 30d, 90d" ])
    end

    it "lists flaky tests of the default branch or of the one asked for" do
      create(:test_case_verdict, test_case: test_case, flaky: true, flaky_reason: "flips", flip_rate: 0.5)
      create(:test_case_verdict, test_case: other_case, branch: "feature", flaky: true, flaky_reason: "flips", flip_rate: 0.2)
      expect(reader.flaky_tests(project.slug)[:data].map { [ _1[:full_name], _1[:flip_rate] ] }).to eq([ [ "Checkout pays", 0.5 ] ])
      expect(reader.flaky_tests(project.slug, branch: "feature")[:data].map { _1[:full_name] }).to eq([ "Login works" ])
    end

    it "lists only running quarantines, the one ending first at the top" do
      create(:quarantine, test_case: test_case, reason: "later", expires_at: 20.days.from_now)
      create(:quarantine, test_case: other_case, reason: "sooner", expires_at: 2.days.from_now)
      create(:quarantine, test_case: create(:test_case, project: project), reason: "over", expires_at: 1.minute.ago)
      list = reader.quarantines(project.slug)
      expect(list[:data].map { _1[:reason] }).to eq(%w[sooner later])
      expect(list[:meta][:total]).to eq(2)
    end
  end
end
