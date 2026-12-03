# An offer received from a supplier after the RFQ invitation went out. Recorded by hand by the
# buyer on the invitations page; the award (one per approval) is the buyer's decision.
class Offer < ApplicationRecord
  include OfferGroups # the groups it covers, a price per group, the award per group

  MAX_DOCUMENT_SIZE = 10.megabytes

  belongs_to :approval
  belongs_to :supplier

  has_one_attached :document # the supplier's quote, usually a PDF

  # buyer: typed in by the buyer (phone call, e-mail). supplier: sent by the supplier from their reply link.
  enum :source, { buyer: "buyer", supplier: "supplier" }, prefix: :from, validate: true

  validates :price, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  # decimal(14, 2): the database refuses 10^12 and more (a supplier typing a long number on the reply page)
  validates :price, numericality: { less_than: 10**12, message: :too_large }, allow_nil: true
  # An answer sent from the reply link has to carry a price (the buyer's own notes may be price-less)
  validates :price, presence: { message: :needed }, on: :supplier_reply
  validates :currency, inclusion: { in: Project::CURRENCIES }, allow_blank: true
  validates :lead_time_days, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :comment, length: { maximum: 1000 }
  validate :document_is_pdf
  validate :delivered_in_the_past

  # The day the order said the supplier would deliver: the order date plus the lead time it announced
  def promised_on
    project = approval.project
    project.closed_at.to_date + lead_time_days if awarded? && project.closed? && lead_time_days
  end

  # Delivered by the promised day; nil when either date is unknown
  def delivered_on_time?
    delivered_on <= promised_on if delivered_on && promised_on
  end

  def days_late
    (delivered_on - promised_on).to_i if delivered_on && promised_on && delivered_on > promised_on
  end

  # An offer without a price is only a note: it cannot win the contract.
  def awardable?
    price.present?
  end

  # Share of the project budget this offer represents, for the "vs budget" display.
  def budget_share
    budget = approval.project.budget_amount
    return if price.blank? || budget.blank? || budget.zero?

    converted = approval.project.in_budget_currency(price, currency)
    converted / budget if converted
  end

  private

  def delivered_in_the_past
    errors.add(:delivered_on, :in_the_future) if delivered_on && delivered_on > Date.current
  end

  def document_is_pdf
    return unless document.attached?

    errors.add(:document, :pdf_only) unless document.content_type == "application/pdf"
    errors.add(:document, :too_big) if document.byte_size > MAX_DOCUMENT_SIZE
  end
end
