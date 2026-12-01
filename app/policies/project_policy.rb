class ProjectPolicy < ApplicationPolicy
  def index?
    true
  end

  # The buyer who owns it, or an approver in one of its approval circuits.
  def show?
    owner? || record.approvals.where.not(status: "withdrawn").exists?(approver_id: user.id) ||
      ApprovalStep.where(approval: record.approvals.where.not(status: "withdrawn"), approver_id: user.id).exists?
  end

  # Same audience as the project itself: its history is no more public than its content.
  def activity?
    show?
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

  # Only an untouched draft: a project that was ever submitted keeps its approval history.
  def destroy?
    owner? && record.draft? && record.approvals.none?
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

  class Scope < ApplicationPolicy::Scope
    def resolve
      scope.involving(user)
    end
  end
end
