# Only approvers decide, so only they name a stand-in for when they are away (always for themselves)
class AbsencePolicy < ApplicationPolicy
  def update?
    user.approver?
  end

  def destroy?
    update?
  end
end
