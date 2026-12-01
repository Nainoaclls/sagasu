namespace :sagasu do
  desc "Give an account a role: bin/rails sagasu:role EMAIL=a@b.example ROLE=auditor (buyer, approver, auditor, viewer)"
  task role: :environment do
    email = ENV["EMAIL"].to_s.strip.downcase
    role = ENV["ROLE"].to_s.strip
    unless email.present? && User.roles.key?(role)
      abort "Usage: bin/rails sagasu:role EMAIL=a@b.example ROLE=#{User.roles.keys.join('|')}"
    end

    user = User.find_by(email: email) || abort("No account with the address #{email}.")
    abort "#{user.name} is already #{role}." if user.role == role
    if user.approval_steps.pending.exists?
      abort "#{user.name} has decisions waiting: they have to be made (or handed over) before the role changes."
    end

    user.update!(role: role)
    puts "#{user.name} (#{email}) is now #{role}."
    puts "A read-only role reads every submitted project, without prices, and changes nothing." if user.read_only?
  end
end
