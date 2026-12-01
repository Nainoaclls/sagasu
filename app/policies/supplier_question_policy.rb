# The buyer who owns the project answers the questions of the suppliers, once the bidder list is approved.
class SupplierQuestionPolicy < ApplicationPolicy
  def update?
    record.approval.approved? && record.approval.project.user_id == user.id
  end
end
