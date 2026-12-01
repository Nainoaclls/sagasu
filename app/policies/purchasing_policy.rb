# The buyer's purchasing overview: their own projects only (PurchasingStats), so any buyer may open it.
class PurchasingPolicy < ApplicationPolicy
  def show?
    user.buyer?
  end
end
