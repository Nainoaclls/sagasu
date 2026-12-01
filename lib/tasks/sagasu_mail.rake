namespace :sagasu do
  desc "Send a test e-mail through the configured SMTP: bin/rails sagasu:mail_test TO=you@example.com"
  task mail_test: :environment do
    to = ENV["TO"].to_s.strip
    abort "Usage: bin/rails sagasu:mail_test TO=you@example.com" if to.blank?

    settings = ActionMailer::Base.smtp_settings
    puts "Environment: #{Rails.env}"
    puts "Delivery:    #{ActionMailer::Base.delivery_method}"
    login = settings[:user_name].present? ? "set" : "none"
    puts "Server:      #{settings[:address]}:#{settings[:port]} (login #{login})"
    puts "Sender:      #{ApplicationMailer.default[:from]}"
    if ApplicationMailer.default[:from] == "from@example.com"
      puts "Warning: SMTP_FROM is not set, the sender is a placeholder: most servers will refuse or flag it."
    end
    unless ActionMailer::Base.delivery_method == :smtp && ActionMailer::Base.perform_deliveries
      abort "SMTP is not configured (set SMTP_ADDRESS and the other SMTP_ variables): nothing would be sent."
    end

    ActionMailer::Base.raise_delivery_errors = true # say what went wrong, here and now
    begin
      SmtpTestMailer.check(to).deliver_now
      puts "Sent to #{to}. Check the inbox, and the spam folder."
    rescue StandardError => e
      puts "Failed: #{e.class}: #{e.message}"
      exit 1
    end
  end
end
