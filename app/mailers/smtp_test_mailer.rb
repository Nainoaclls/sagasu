# A one-line message to check that Sagasu's e-mail settings work: bin/rails sagasu:mail_test TO=you@example.com
class SmtpTestMailer < ApplicationMailer
  def check(to)
    mail to: to, subject: "Sagasu — e-mail test",
         body: "If you read this, Sagasu can send e-mail with the settings it runs with.\n" \
               "Sent at #{I18n.l(Time.current, format: :long)} from #{ApplicationMailer.default[:from]}.\n"
  end
end
