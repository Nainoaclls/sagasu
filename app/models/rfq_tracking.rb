# Where each supplier of an approved bidder list stands: not contacted, waiting for an answer, late, answered
# (an offer was recorded) or declined. Computed from the invitations, the offers and the due date: nothing
# is stored about the state itself, only what the buyer did (sent, reminded, declined).
class RfqTracking
  # Without a due date, a sent invitation is "late" after this long without an answer
  LATE_AFTER = 7.days
  # How close to the due date a last reminder is worth suggesting
  DUE_SOON = 2.days

  Row = Struct.new(:supplier, :invitation, :offer, :state, keyword_init: true)

  def initialize(approval)
    @approval = approval
  end

  def rows
    @rows ||= suppliers.map do |supplier|
      invitation = invitations[supplier.id] || RfqInvitation.new(approval: @approval, supplier: supplier)
      offer = offers[supplier.id]
      Row.new(supplier: supplier, invitation: invitation, offer: offer, state: state_for(invitation, offer))
    end
  end

  # { replied: 2, waiting: 1, ... } in the order the page shows them, zero counts left out
  def counts
    %i[replied late waiting declined not_sent].index_with { |state| rows.count { |row| row.state == state } }
                                              .select { |_, count| count.positive? }
  end

  def late_count
    rows.count { |row| row.state == :late }
  end

  # The due date is DUE_SOON away or less (and not past): the last moment for a reminder
  def due_soon?
    due = @approval.rfq_due_on
    due.present? && Date.current.between?(due - DUE_SOON, due)
  end

  def days_left
    (@approval.rfq_due_on - Date.current).to_i if @approval.rfq_due_on
  end

  # Suppliers that were contacted and have not answered, nor declined (reminders go to them)
  def unanswered
    rows.select { |row| %i[waiting late].include?(row.state) }
  end

  private

  def state_for(invitation, offer)
    return :declined if invitation.declined?
    return :replied if offer
    return :not_sent unless invitation.sent?

    late?(invitation) ? :late : :waiting
  end

  def late?(invitation)
    return Date.current > @approval.rfq_due_on if @approval.rfq_due_on

    invitation.sent_at < LATE_AFTER.ago
  end

  def suppliers
    ids = @approval.snapshot_groups.flat_map { |group| Array(group["suppliers"]).map { |entry| entry["id"] } }.uniq
    Supplier.where(id: ids).sort_by { |supplier| ids.index(supplier.id) }
  end

  # Straight from the database: the approval's loaded associations may hold records the page just built
  # (a blank offer form, an invitation not saved yet) that must not count as an answer
  def invitations
    @invitations ||= RfqInvitation.where(approval_id: @approval.id).index_by(&:supplier_id)
  end

  def offers
    @offers ||= Offer.where(approval_id: @approval.id).index_by(&:supplier_id)
  end
end
