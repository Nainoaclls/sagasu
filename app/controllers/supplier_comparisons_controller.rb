# Side-by-side comparison of a group's candidate suppliers, for whoever may see the project.
class SupplierComparisonsController < ApplicationController
  def show
    item_group = ItemGroup.includes(:project, group_suppliers: :supplier).find(params[:item_group_id])
    authorize item_group, :compare?
    @comparison = SupplierComparison.new(item_group, user: current_user)
    # The candidates on a map (when MAPBOX_ACCESS_TOKEN is set): who is close to whom, and to the site
    @map_suppliers = @comparison.columns.map(&:supplier).select { |s| s.latitude.present? && s.longitude.present? }
  end
end
