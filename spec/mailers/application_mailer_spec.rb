# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationMailer do
  let(:mailer) do
    Class.new(described_class) do
      def self.name = "ProbeMailer"
      def probe = mail(to: "anna@example.com", subject: "Hi", body: "Hello")
    end
  end

  def deliver_and_capture_log
    logged = []
    allow(ActionMailer::Base.logger).to receive(:info).and_wrap_original do |original, *args, &block|
      logged << args.first
      original.call(*args, &block)
    end
    mailer.probe.deliver_now
    logged.join("\n")
  end

  it "logs plainly that a development (:file) delivery is not sent" do
    Dir.mktmpdir do |dir|
      allow(mailer).to receive_messages(delivery_method: :file, file_settings: { location: dir })

      expect(deliver_and_capture_log).to include("ProbeMailer#probe (1 recipient(s)): NOT sent, written to tmp/mails")
      expect(Dir.children(dir)).to eq([ "anna@example.com" ])
    end
  end

  it "names the delivery method otherwise and never logs the address" do
    log = deliver_and_capture_log

    expect(log).to include("ProbeMailer#probe (1 recipient(s)): handed to :test delivery")
    expect(log).not_to include("anna@example.com")
  end
end
