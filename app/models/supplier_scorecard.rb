# A supplier's track record, from what Sagasu already holds: how often it was invited, how often and how fast it
# answered, how often it won. Computed, never stored, and only over the projects the reader may open (the
# `projects` scope): no project, price or other buyer is named, only counts and a median.
class SupplierScorecard
  def initialize(supplier, projects:)
    @supplier = supplier
    @projects = projects
  end

  # Invitations that actually went out
  def invited
    invitations.size
  end

  # Invitations that got an offer back
  def answered
    invitations.count { |invitation| offers.key?(invitation.approval_id) }
  end

  def declined
    invitations.count(&:declined?)
  end

  # Share of the invitations that got an offer back, 0..100; nil when nothing went out
  def answer_rate
    (answered * 100.0 / invited).round if invited.positive?
  end

  # Median days between the invitation and the offer (rounded to a tenth); nil without an answer
  def reply_days
    days = invitations.filter_map do |invitation|
      offer = offers[invitation.approval_id]
      next unless offer

      answered_at = offer.submitted_at || offer.created_at
      ((answered_at - invitation.sent_at) / 1.day).clamp(0..)
    end
    median(days)&.round(1)
  end

  # Offers with a price, and how many of them were awarded (on an approved list)
  def quoted
    offers.values.count { |offer| offer.price.present? }
  end

  def won
    offers.values.count(&:awarded?)
  end

  # Awarded offers whose delivery was recorded against a promised day, and how many of them were on time
  def deliveries
    delivered.size
  end

  def on_time
    delivered.count(&:delivered_on_time?)
  end

  def any?
    invited.positive? || quoted.positive?
  end

  private

  def invitations
    @invitations ||= RfqInvitation.sent.joins(:approval).where(supplier: @supplier)
                                  .where(approvals: { project_id: @projects.select(:id) }).to_a
  end

  # The supplier's offer on each approval, by approval id
  def offers
    @offers ||= Offer.joins(:approval).where(supplier: @supplier, approvals: { project_id: @projects.select(:id) })
                     .includes(approval: :project).index_by(&:approval_id)
  end

  def delivered
    @delivered ||= offers.values.reject { |offer| offer.delivered_on_time?.nil? }
  end

  def median(values)
    return if values.empty?

    sorted = values.sort
    middle = sorted.size / 2
    sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
  end
end
