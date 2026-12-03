# frozen_string_literal: true

class ApplicationMailer < ActionMailer::Base
  default from: email_address_with_name("library@example.com", "City Library")
  layout "mailer"

  # Action Mailer logs "Delivered mail" whatever the delivery method; in development (:file, see ADR 22) nothing reaches
  # a mail server, so say plainly what happens to each message. The line carries no personal data (mailers override
  # log_reference with record ids); the full message is logged only at debug level, i.e. in development.
  before_deliver :log_delivery

  private

  def log_reference = "#{message.to.size} recipient(s)"

  def log_delivery
    outcome = delivery_method == :file ? "NOT sent, written to tmp/mails (demo)" : "handed to :#{delivery_method} delivery"
    logger.info "#{self.class.name}##{action_name} (#{log_reference}): #{outcome}"
  end
end
