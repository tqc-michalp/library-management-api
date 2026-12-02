class ApplicationMailer < ActionMailer::Base
  default from: email_address_with_name("library@example.com", "City Library")
  layout "mailer"
end
