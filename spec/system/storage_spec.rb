require "rails_helper"

# Files CI uploads: stored, shown, served only to members, and gone after retention.
RSpec.describe "Stored attachments", type: :system do
  let(:organization) { create(:organization) }
  let(:member) { create(:user).tap { |u| create(:membership, organization: organization, user: u, role: "member") } }
  let(:project) { create(:project, organization: organization, name: "Shop") }
  let(:png) { Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==") }
  let(:html) { "<script>document.title='owned'</script>" }

  def fetch(path)
    page.evaluate_async_script(<<~JS, path)
      const [path, done] = arguments;
      fetch(path, { credentials: "same-origin", cache: "no-store" }).then(async (r) => done({
        status: r.status, type: r.headers.get("content-type"), disposition: r.headers.get("content-disposition"),
        policy: r.headers.get("content-security-policy"), body: await r.text()
      }));
    JS
  end

  def upload
    result = build_result("status" => "failed", "full_name" => "Checkout pays",
                          "failure" => { "message" => "boom", "exception_class" => "RuntimeError" },
                          "attachments" => [ { "name" => "screenshot", "content_type" => "image/png", "part" => "att_shot" },
                                             { "name" => "page.html", "content_type" => "text/html", "part" => "att_dom" } ])
    _, token = ApiToken.issue!(project: project, name: "CI")
    answer = upload_run(token, build_payload(results: [ result ]),
                        "att_shot" => [ "shot.png", "image/png", png ], "att_dom" => [ "page.html", "text/html", html ])
    expect(answer.code).to eq("201"), answer.body
  end

  # Attachment ids repeat between specs and the browser may keep a file for five minutes.
  before do
    visit new_session_path
    page.driver.browser.execute_cdp("Network.clearBrowserCache")
  end

  after { ActiveStorage::Blob.find_each { |blob| blob.service.delete(blob.key) } }

  it "shows the screenshot, only ever downloads HTML, and hides both from strangers" do
    signed_in_as(member)
    upload
    visit project_build_path(project, Build.sole)
    image = find("img[alt=screenshot]")
    width = page.evaluate_async_script("const [img, done] = arguments; img.decode().then(() => done(img.naturalWidth));", image)
    expect(width).to eq(1)
    link = find_link("page.html")[:href]

    file = fetch(link)
    expect(file).to include("status" => 200, "body" => html)
    expect(file["disposition"]).to start_with("attachment")
    expect(file["policy"]).to include("sandbox")
    shot = fetch(image[:src])
    expect(shot["disposition"]).to start_with("inline")
    expect(shot["type"]).to eq("image/png")

    signed_out!
    signed_in_as(create(:user))
    expect(fetch(link)["status"]).to eq(404)
  end

  it "says the files expired once retention has removed them" do
    signed_in_as(member)
    upload
    Run.update_all(created_at: 31.days.ago)
    paths = ActiveStorage::Blob.all.map { |blob| blob.service.path_for(blob.key) }
    expect(paths.map { File.exist?(_1) }).to eq([ true, true ])
    Retention::Purge.new(pause: 0).call
    expect(paths.map { File.exist?(_1) }).to eq([ false, false ])
    visit project_build_path(project, Build.sole)
    expect(page).to have_css("[data-testid=attachments-expired]", text: "Attachments expired after 30 days.")
    expect(page).to have_no_css("img[alt=screenshot]")
  end
end
