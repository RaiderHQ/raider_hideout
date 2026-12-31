require "net/http"
require "socket"

module BrowserHelpers
  def sign_in_with(email, password = "password123")
    visit new_session_path
    fill_in "email_address", with: email
    fill_in "password", with: password
    click_on "Sign in"
  end

  def signed_in_as(user)
    sign_in_with(user.email_address)
    expect(page).to have_current_path(root_path)
  end

  def signed_out!
    Capybara.reset_sessions!
  end

  # A real HTTP request to the running app, as CI or a script makes it. Needs a page visit first.
  def http(method, path, token: nil, body: nil, headers: {})
    server = Capybara.current_session.server
    request = Net::HTTPGenericRequest.new(method.to_s.upcase, !body.nil?, true, path, headers)
    request["Authorization"] = "Bearer #{token}" if token
    request.body = body if body
    Net::HTTP.start(server.host, server.port) { |client| client.request(request) }
  end

  def upload_run(token, payload, files = {})
    boundary = "raider#{SecureRandom.hex(8)}"
    parts = [ %(Content-Disposition: form-data; name="payload"\r\n\r\n#{payload.to_json}) ]
    files.each do |name, (filename, type, bytes)|
      parts << %(Content-Disposition: form-data; name="#{name}"; filename="#{filename}"\r\nContent-Type: #{type}\r\n\r\n#{bytes})
    end
    body = parts.map { "--#{boundary}\r\n#{_1}\r\n" }.join + "--#{boundary}--\r\n"
    http(:post, "/api/v1/runs", token: token, body: body.b,
                                headers: { "Content-Type" => "multipart/form-data; boundary=#{boundary}" })
  end

  # Stands in for Slack on this computer and keeps what was posted to it.
  def webhook_receiver(status: 200)
    received = Queue.new
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      loop do
        client = server.accept
        length = 0
        while (line = client.gets) && line != "\r\n"
          length = line.split.last.to_i if line.downcase.start_with?("content-length:")
        end
        received << JSON.parse(client.read(length))
        client.write("HTTP/1.1 #{status} Answer\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        client.close
      end
    rescue IOError
      # closed by stop_receivers
    end
    (@receivers ||= []) << [ server, thread ]
    [ "http://127.0.0.1:#{server.addr[1]}/hooks/SECRETPART1234", received ]
  end

  def stop_receivers
    Array(@receivers).each do |server, thread|
      server.close
      thread.join
    end
  end

  def mailed_path(mail)
    body = (mail.text_part || mail).body.to_s
    URI.parse(body[%r{https?://\S+}]).request_uri
  end
end

RSpec.configure do |c|
  c.include BrowserHelpers, type: :system
  c.after(type: :system) { stop_receivers }
end
