# frozen_string_literal: true

require "rails_helper"
require "puma/configuration"
require "puma/server"

# Puma rejects some requests before they reach Rails; config/puma.rb must still answer them with the error envelope.
RSpec.describe "Errors raised by Puma" do
  let(:config) { Puma::Configuration.new(config_files: [ Rails.root.join("config/puma.rb").to_s ]).tap { it.load } }
  let(:handler) { config._options[:lowlevel_error_handler] }
  let(:server) do
    Puma::Server.new(->(_env) { raise "secret internal detail" }, nil,
                     lowlevel_error_handler: handler, log_writer: Puma::LogWriter.null)
  end
  let!(:port) { server.add_tcp_listener("127.0.0.1", 0).then { server.connected_ports.first } }

  before { server.run }
  after { server.stop(true) }

  def raw_request(request_line)
    TCPSocket.open("127.0.0.1", port) do |socket|
      socket.write("#{request_line}\r\nHost: localhost\r\nConnection: close\r\n\r\n")
      head, body = socket.read.split("\r\n\r\n", 2)
      [ head[/\AHTTP\/1\.\d (\d+)/, 1].to_i, head[/^content-type: (.+)$/i, 1]&.strip, JSON.parse(body) ]
    end
  end

  {
    "an unknown HTTP method" => [ "FOO /api/v1/books HTTP/1.1", 501, "not_implemented", "Not Implemented" ],
    "a malformed request line" => [ "GET /api/v1/books HTTP/1.1 junk", 400, "bad_request", "Bad Request" ],
    "an exception escaping the app" => [ "GET /api/v1/books HTTP/1.1", 500, "internal_error", "Internal Server Error" ]
  }.each do |reason, (request_line, status, code, message)|
    it "answers #{reason} with #{status} #{code}" do
      expect(raw_request(request_line)).to eq(
        [ status, "application/json; charset=utf-8", { "error" => { "code" => code, "message" => message, "details" => {} } } ]
      )
    end
  end
end
