class ApplicationMailer < ActionMailer::Base
  # SMTP_FROM: the sender of every e-mail (a real address of the sending domain, or SPF/DKIM will fail)
  default from: ENV.fetch("SMTP_FROM", "from@example.com")
  layout "mailer"
end
