class ApplicationMailer < ActionMailer::Base
  default from: email_address_with_name("library@example.com", "City Library")
  layout "mailer"

  # Action Mailer logs "Delivered mail" whatever the delivery method; in development (:file, see ADR 22) nothing reaches
  # a mail server, so say plainly what happens to each message. The full message follows in the log (debug level).
  before_deliver :log_delivery

  private

  def log_delivery
    outcome = delivery_method == :file ? "NOT sent, written to tmp/mails (demo)" : "handed to :#{delivery_method} delivery"
    logger.info "#{self.class.name}##{action_name} to #{message.to.to_sentence}: #{outcome}"
  end
end
