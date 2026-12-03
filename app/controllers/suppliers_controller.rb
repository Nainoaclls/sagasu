class SuppliersController < ApplicationController
  include SupplierReviews

  PER_PAGE = 24

  # Story 9: search. Also renders a compact result list inside a project group (turbo frame).
  def index
    # Suppliers the company no longer works with only when asked for, and never in the list to add to a group
    show_inactive = params[:inactive] == "1" && params[:item_group_id].blank?
    suppliers = show_inactive ? policy_scope(Supplier) : policy_scope(Supplier).active
    suppliers = suppliers.in_region(params[:region])
    @suppliers = suppliers.filter_by(query: params[:query], category: params[:category],
                                     area: params[:area], certification: params[:certification],
                                     max_lead_time: params[:max_lead_time])
    return render_picker if params[:item_group_id].present?

    # Overview map of every geocoded supplier, independent of the current search
    @map_suppliers = policy_scope(Supplier).with_coordinates
    @total = @suppliers.count
    @page = [params[:page].to_i, 1].max
    @suppliers = @suppliers.offset((@page - 1) * PER_PAGE).limit(PER_PAGE).includes(:homologations)
  end

  # Story 10: profile and colleagues' reviews
  def show
    @supplier = Supplier.find(params[:id])
    authorize @supplier
    load_supplier_reviews(@supplier)
    @review = new_review
    @map_suppliers = @supplier.latitude.present? && @supplier.longitude.present? ? [@supplier] : []
  end

  def new
    @supplier = Supplier.new(category: MaterialCategory::OTHER)
    authorize @supplier
  end

  def create
    @supplier = Supplier.new(supplier_params)
    authorize @supplier

    if @supplier.save
      redirect_to @supplier, notice: t("supplier_management.flashes.created", name: @supplier.name),
                             status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @supplier = Supplier.find(params[:id])
    authorize @supplier
  end

  def update
    @supplier = Supplier.find(params[:id])
    authorize @supplier

    if @supplier.update(supplier_params)
      redirect_to @supplier, notice: t("supplier_management.flashes.updated"), status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  private

  # Coming from "rate your suppliers" (?project_id=), the review is for that project and kept to its people;
  # otherwise it is shared with the organization
  def new_review
    @rated_project = policy_scope(Project).find_by(id: params[:project_id]) if params[:project_id].present?
    if @rated_project
      Review.new(rating: 4, visibility: "project", project: @rated_project, ai_usable: true)
    else
      Review.new(rating: 4, visibility: "organization", ai_usable: true)
    end
  end

  def supplier_params
    params.require(:supplier).permit(:name, :category, :description, :website, :erp_vendor_code, :city, :prefecture,
                                     :country,
                                     :monthly_capacity, :capacity_unit, :lead_time_days, :certifications_text,
                                     :contact_name, :email, :phone, :active, delivery_areas: [])
  end

  # Compact results inside a project group, to add a supplier found by search
  def render_picker
    item_group = ItemGroup.find(params[:item_group_id])
    authorize item_group, :update?
    render partial: "suppliers/picker",
           locals: { suppliers: @suppliers.limit(8), item_group: item_group,
                     linked_ids: item_group.group_suppliers.pluck(:supplier_id) }
  end
end
