# Telling the suppliers how it ended, on the buyer's click: an award notice with the purchase order (PDF) to each
# awarded supplier, and a thank-you to each supplier who quoted and was not chosen. A supplier is told once
# (offers.award_notified_at / regret_notified_at), so a second click only reaches the ones not told yet. A
# thank-you waits until every group the supplier quoted for has been awarded to someone else. Suppliers with no
# e-mail address are skipped (and counted: the buyer tells them another way).
class OutcomeAnnouncement
  Result = Struct.new(:sent, :failed, :skipped, keyword_init: true)

  # What a failed delivery can raise (a refused connection, a timeout, the server saying no)
  MAIL_ERRORS = [Net::SMTPError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, SocketError].freeze

  def initialize(approval)
    @approval = approval
  end

  # Awarded offers whose supplier was not told yet
  def awards
    @awards ||= offers.select { |offer| offer.awarded? && offer.award_notified_at.nil? }
  end

  # Quoted, not chosen for any group, every group of theirs awarded elsewhere, not told yet
  def regrets
    @regrets ||= begin
      open_groups = @approval.uncovered_group_indexes
      offers.select do |offer|
        !offer.awarded? && offer.regret_notified_at.nil? && offer.price.present? &&
          !offer.scope_indexes.intersect?(open_groups)
      end
    end
  end

  def deliverable(list)
    list.select { |offer| offer.supplier.email.present? }
  end

  # Nothing to send (all told, or nothing awarded yet)
  def none?
    deliverable(awards).empty? && deliverable(regrets).empty?
  end

  def send_all!(user:)
    outcomes = deliverable(awards).map { |offer| deliver(offer, :award, :award_notified_at, user) } +
               deliverable(regrets).map { |offer| deliver(offer, :regret, :regret_notified_at, user) }
    Result.new(sent: outcomes.count(true), failed: outcomes.count(false),
               skipped: (awards + regrets).count { |offer| offer.supplier.email.blank? })
  end

  private

  def offers
    @offers ||= @approval.offers.includes(:supplier).to_a
  end

  def deliver(offer, kind, column, user)
    language = RfqInvitationBuilder.default_language(offer.supplier)
    RfqInvitationMailer.with(offer: offer, user: user, language: language).public_send(kind).deliver_now
    offer.update_column(column, Time.current)
    true
  rescue *MAIL_ERRORS => e
    Rails.logger.warn("Outcome e-mail to supplier ##{offer.supplier_id} failed: #{e.class}")
    false
  end
end
