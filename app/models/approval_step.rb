# One approver's turn in an approval circuit (Approval#circuit):
# - parallel: every step starts pending, all must approve;
# - sequential: only the first step starts pending, each approval wakes the next.
# A return anywhere ends the whole approval as returned; remaining steps are skipped.
class ApprovalStep < ApplicationRecord
  belongs_to :approval
  belongs_to :approver, class_name: "User"
  belongs_to :delegated_from, class_name: "User", optional: true # who handed this step over, if anyone

  enum :status, { waiting: "waiting", pending: "pending", approved: "approved",
                  returned: "returned", skipped: "skipped" }, default: :pending, validate: true

  validates :comment, length: { maximum: 1000 }
  validates :comment, presence: { message: :required_to_return }, if: :returned?
  validates :approver_id, uniqueness: { scope: :approval_id }
  validate :approver_has_approver_role

  scope :in_order, -> { order(:position) }

  private

  def approver_has_approver_role
    errors.add(:approver, :approver_role) unless approver&.approver?
  end
end
