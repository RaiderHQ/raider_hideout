require "rails_helper"
require "open3"

# The commands an admin types on the server, run for real against a database of their own.
RSpec.describe "Server commands", type: :system do
  self.use_transactional_tests = false

  before(:all) do
    @dir = Pathname(Dir.mktmpdir("hideout-commands"))
    @env = { "DATABASE_URL" => "sqlite3:#{@dir.join('server.sqlite3')}", "BACKUP_DIR" => @dir.join("backups").to_s,
             "RAILS_ENV" => "test", "BACKUP_BUCKET" => nil }
    run!("bin/rails", "db:schema:load")
  end

  after(:all) { FileUtils.remove_entry(@dir) }

  def run(*command, **env) = Open3.capture3(@env.merge(env.transform_keys(&:to_s)), *command, chdir: Rails.root.to_s)

  def run!(*command, **env)
    out, err, status = run(*command, **env)
    raise "#{command.join(' ')} failed: #{err}#{out}" unless status.success?

    out
  end

  def query(sql, file = @dir.join("server.sqlite3"))
    db = SQLite3::Database.new(file.to_s, readonly: true)
    db.execute(sql)
  ensure
    db&.close
  end

  it "sets up, issues tokens and reset links, purges old results, and backs up and restores" do
    setup = run!("bin/rails", "hideout:setup", EMAIL: "admin@example.com", ORG: "Acme", PROJECT: "Shop")
    expect(setup).to match(/^password: \w{20}$/).and match(/^RAIDER_TOKEN=\S+$/)
    expect(query("SELECT email_address FROM users")).to eq([ [ "admin@example.com" ] ])
    _, err, status = run("bin/rails", "hideout:setup", EMAIL: "b@example.com", ORG: "B", PROJECT: "B")
    expect([ status.success?, err ]).to match([ false, /users already exist/ ])

    expect(run!("bin/rails", "hideout:token", PROJECT: "shop")).to match(/\ARAIDER_TOKEN=\S+$/)
    expect(query("SELECT COUNT(*) FROM api_tokens")).to eq([ [ 2 ] ])
    link = run!("bin/rails", "hideout:password_link", EMAIL: "Admin@Example.com")
    expect(link).to match(%r{/passwords/edit\?token=\S+})

    run!("bin/rails", "runner", <<~RUBY)
      project = Project.sole
      build = project.builds.create!(build_key: "old", created_at: 100.days.ago)
      run = build.runs.create!(project: project, client_run_id: "old", schema_version: 1, created_at: 100.days.ago)
      test_case = project.test_cases.create!(full_name: "Old", file_path: "a_spec.rb", test_key: "k", created_at: 100.days.ago)
      run.test_results.create!(test_case: test_case, identifier: "1", status: "passed")
    RUBY
    expect(run!("bin/rails", "retention:dry_run")).to include("Would purge: runs=1 results=1")
    expect(query("SELECT COUNT(*) FROM test_results")).to eq([ [ 1 ] ])
    expect(run!("bin/rails", "retention:run")).to include("Purged: runs=1 results=1")
    expect(query("SELECT COUNT(*) FROM test_results")).to eq([ [ 0 ] ])
    expect(query("SELECT COUNT(*) FROM runs")).to eq([ [ 1 ] ])

    written = run!("bin/rails", "backup:create")[/Backup written: (\S+)/, 1]
    expect(File.stat(written).mode & 0o777).to eq(0o600)
    restored = run!("bin/rails", "backup:restore", FILE: written)[/Restored and checked: (\S+)/, 1]
    expect(query("SELECT email_address FROM users", restored)).to eq([ [ "admin@example.com" ] ])

    broken = @dir.join("broken.sqlite3.gz").tap { _1.write("not a backup") }
    _, err, status = run("bin/rails", "backup:restore", FILE: broken.to_s)
    expect([ status.success?, err ]).to match([ false, /broken.sqlite3.gz is not a valid backup/ ])
  end
end
