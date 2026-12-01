# An offer received from a supplier after the RFQ invitation went out. Recorded by hand by the
# buyer on the invitations page; the award (one per approval) is the buyer's decision.
class Offer < ApplicationRecord
  MAX_DOCUMENT_SIZE = 10.megabytes

  belongs_to :approval
  belongs_to :supplier

  has_one_attached :document # the supplier's quote, usually a PDF

  # buyer: typed in by the buyer (phone call, e-mail). supplier: sent by the supplier from their reply link.
  enum :source, { buyer: "buyer", supplier: "supplier" }, prefix: :from, validate: true

  validates :price, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  # An answer sent from the reply link has to carry a price (the buyer's own notes may be price-less)
  validates :price, presence: { message: :needed }, on: :supplier_reply
  validates :currency, inclusion: { in: Project::CURRENCIES }, allow_blank: true
  validates :lead_time_days, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :comment, length: { maximum: 1000 }
  validate :document_is_pdf

  # An offer without a price is only a note: it cannot win the contract.
  def awardable?
    price.present?
  end

  # The snapshot groups this offer covers: the ones where the supplier is on the bidder list
  def scope_indexes
    approval.group_indexes_for(supplier_id)
  end

  def scope_titles
    groups = approval.snapshot_groups
    scope_indexes.map { |index| groups[index]["title"] }
  end

  # The other awarded offers that cover a group this one covers: awarding this one takes those groups over.
  # An offer from outside the snapshot (no group at all) replaces every award, as it always did.
  def overlapping_awards
    others = approval.offers.where(awarded: true).where.not(id: id).includes(:supplier)
    mine = scope_indexes
    others.select { |other| mine.empty? || other.scope_indexes.empty? || other.scope_indexes.intersect?(mine) }
  end

  # An award is per group: several offers can be awarded together when they cover different groups. Awarding
  # an offer takes over the groups of an offer already awarded (that one is withdrawn). The lock makes two
  # awards at once wait for each other. Raises when the offer has no price (callers check awardable?).
  def award!
    unless awardable?
      errors.add(:price, :blank)
      raise ActiveRecord::RecordInvalid, self
    end

    approval.with_lock do
      overlapping_awards.each(&:unaward!)
      update!(awarded: true, awarded_at: Time.current)
    end
  end

  # The buyer takes the award back: the groups are open again
  def unaward!
    update!(awarded: false, awarded_at: nil)
  end

  # Share of the project budget this offer represents, for the "vs budget" display.
  def budget_share
    budget = approval.project.budget_amount
    return if price.blank? || budget.blank? || budget.zero?
    return unless currency.blank? || currency == approval.project.budget_currency

    price / budget
  end

  private

  def document_is_pdf
    return unless document.attached?

    errors.add(:document, :pdf_only) unless document.content_type == "application/pdf"
    errors.add(:document, :too_big) if document.byte_size > MAX_DOCUMENT_SIZE
  end
end
