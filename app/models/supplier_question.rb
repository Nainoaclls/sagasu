# A question a supplier asked from their reply page, and the buyer's answer. An answer can be shared with every
# supplier invited (the question without its author), or stay between the buyer and the one who asked.
class SupplierQuestion < ApplicationRecord
  MAX_PER_SUPPLIER = 10 # a supplier asks what they need, not an endless stream

  belongs_to :approval
  belongs_to :supplier
  belongs_to :answered_by, class_name: "User", optional: true

  validates :body, presence: true, length: { maximum: 1_000 }
  validates :answer, length: { maximum: 2_000 }
  validate :not_too_many, on: :create

  scope :answered, -> { where.not(answered_at: nil) }
  scope :open, -> { where(answered_at: nil) }
  scope :oldest_first, -> { order(:created_at, :id) }

  def answered?
    answered_at.present?
  end

  # The buyer answers; shared = every supplier invited sees the answer (not who asked)
  def answer!(text, shared:, by:)
    update!(answer: text.to_s.strip, shared: shared, answered_by: by, answered_at: Time.current)
  end

  # What every supplier invited may read: answered and shared
  def self.published_for(approval)
    approval.supplier_questions.answered.where(shared: true).oldest_first
  end

  private

  def not_too_many
    return unless approval && supplier
    return if approval.supplier_questions.where(supplier: supplier).count < MAX_PER_SUPPLIER

    errors.add(:base, :too_many, count: MAX_PER_SUPPLIER)
  end
end
