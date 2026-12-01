# A saved circuit is its owner's shortcut: nobody else sees it or deletes it.
class ApprovalCircuitPolicy < ApplicationPolicy
  def destroy?
    record.user_id == user.id
  end
end
