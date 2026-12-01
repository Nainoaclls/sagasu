class ApprovalPolicy < ApplicationPolicy
  def index?
    user.approver?
  end

  # The buyer submits their own editable bidder list
  def create?
    ProjectPolicy.new(user, record.project).submit?
  end

  # Only an approver whose step is pending decides, and only while the approval is pending
  def update?
    record.pending? && record.steps.pending.exists?(approver_id: user.id)
  end

  # Only the approver whose turn it is hands their decision over, and only once (the colleague decides)
  def delegate?
    record.pending? && record.steps.pending.exists?(approver_id: user.id, delegated_from_id: nil)
  end

  # The buyer who sent it takes it back, as long as the approval is still pending
  def withdraw?
    record.project.user_id == user.id && record.pending?
  end

  # The buyer who sent it reminds the approvers whose decision is awaited
  def remind?
    withdraw?
  end

  # The approval form (PDF) belongs to the buyer who sent it and the circuit's approvers.
  # A withdrawn submission has no decision to put on a form.
  def document?
    return false if record.withdrawn?
    return true if record.project.user_id == user.id
    return true if user.auditor?

    record.steps.where(approver_id: user.id).exists? || record.approver_id == user.id
  end

  # The dates of the approval as a calendar file: the buyer who sent it and the circuit's approvers
  def calendar?
    document?
  end

  class Scope < ApplicationPolicy::Scope
    # The approvals where the user has a step in the circuit.
    def resolve
      scope.where(id: ApprovalStep.where(approver_id: user.id).select(:approval_id))
    end
  end
end
