# Certificates are part of the supplier record: buyers keep them, everyone signed in reads them.
class HomologationPolicy < ApplicationPolicy
  def create?
    SupplierPolicy.new(user, record.supplier).update?
  end

  def destroy?
    create?
  end
end
