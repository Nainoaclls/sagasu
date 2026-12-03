class ProjectPolicy < ApplicationPolicy
  def index?
    true
  end

  # The buyer who owns it, an approver in one of its approval circuits, or a read-only reader (auditor, viewer)
  # once it has been submitted: a draft is still its owner's work.
  def show?
    participant? || (user.read_only? && !record.draft?)
  end

  # The history and the conversation: the people involved, and the auditor (who reads, never writes)
  def activity?
    participant? || (user.auditor? && !record.draft?)
  end

  def create?
    user.buyer?
  end

  # Materials, groups and suppliers can change only while the list is a draft or returned.
  def edit_content?
    owner? && record.editable?
  end

  def submit?
    edit_content?
  end

  # Details (title, client, budget) change under the same rule as the content.
  def edit?
    edit_content?
  end

  def update?
    edit?
  end

  # Only an untouched draft: a project that was ever submitted keeps its approval history, and one that reviews
  # were written for keeps them (they are shared with its people only; archive it instead).
  def destroy?
    owner? && record.draft? && record.approvals.none? && record.reviews.none?
  end

  def duplicate?
    owner? && user.buyer?
  end

  # The buyer places the order once the contract is awarded, and can take it back
  def place_order?
    owner? && record.approved? && !record.closed? && record.awarded_offers.exists?
  end

  def reopen_order?
    owner? && record.closed?
  end

  # The placed order as a CSV for the ERP: prices, so the owner only, once the order is placed
  def order_export?
    owner? && record.closed?
  end

  # Put away a finished project, or bring it back: the buyer who owns it
  def archive?
    owner? && user.buyer? && !record.archived? && !record.pending_approval?
  end

  def unarchive?
    owner? && user.buyer? && record.archived?
  end

  private

  def owner?
    record.user_id == user.id
  end

  # Their own project, or one they were asked to approve
  def participant?
    owner? || record.approvals.where.not(status: "withdrawn").exists?(approver_id: user.id) ||
      ApprovalStep.where(approval: record.approvals.where.not(status: "withdrawn"), approver_id: user.id).exists?
  end

  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.where.not(status: "draft") if user.read_only?

      scope.involving(user)
    end
  end
end
