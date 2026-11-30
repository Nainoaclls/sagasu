# Side-by-side comparison of a group's candidate suppliers, for whoever may see the project. The owner of an
# editable project can also bring suppliers in and take them out from here (GroupSuppliersController).
class SupplierComparisonsController < ApplicationController
  def show
    item_group = ItemGroup.includes(:project, group_suppliers: :supplier).find(params[:item_group_id])
    authorize item_group, :compare?
    @comparison = SupplierComparison.new(item_group, user: current_user)
    @can_edit = policy(item_group).update?
  end
end
