class ProjectsController < ApplicationController
  include ProjectWorkspace

  # Story 3 (dashboard)
  def index
    visible = policy_scope(Project)
    @archived = params[:archived] == "1"
    @archived_count = visible.archived.count
    @projects = (@archived ? visible.archived : visible.unarchived)
                .includes(:user, :items, item_groups: { group_suppliers: { supplier: :homologations } },
                                         approvals: :approver).recent_first
    @stats = DashboardStats.new(@projects)
    # What is put away asks nothing of the buyer
    @todo = TodoList.new(current_user, @archived ? [] : @projects)
  end

  # Stories 4 to 14 happen on this page: the bidder list workspace
  def show
    load_workspace(params[:id])
    authorize @project
  end

  # The placed order as a CSV the ERP imports: one line per material (prices: owner only)
  def order_export
    @project = Project.find(params[:id])
    authorize @project
    export = OrderExport.new(@project)
    send_data export.render, filename: export.filename, type: "text/csv; charset=utf-8", disposition: "attachment"
  end

  # The full dossier (PDF): same audience as the Conversation; prices only for the project owner.
  def dossier
    @project = Project.find(params[:id])
    authorize @project, :activity?

    dossier = ProjectDossier.new(@project, include_prices: @project.user_id == current_user.id,
                                           locale: I18n.locale)
    send_data dossier.render, filename: dossier.filename,
                              type: "application/pdf", disposition: "inline"
  end

  def new
    @project = current_user.projects.new(budget_currency: "JPY")
    authorize @project
  end

  def create
    @project = current_user.projects.new(project_params)
    authorize @project

    if @project.save
      redirect_to @project, notice: created_notice, status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @project = Project.find(params[:id])
    authorize @project
  end

  def update
    @project = Project.find(params[:id])
    authorize @project

    if @project.update(project_params.except(:materials_text))
      redirect_to @project, notice: t("project_management.flashes.updated"), status: :see_other
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    project = Project.find(params[:id])
    authorize project
    # Under a row lock, checked again: a submission or a review arriving at the same moment is never lost with it
    deleted = project.with_lock { policy(project).destroy? && project.destroy }
    return deletion_refused(project) unless deleted

    redirect_to projects_path, notice: t("project_management.flashes.deleted", title: project.title),
                               status: :see_other
  rescue ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
    deletion_refused(project)
  end

  def duplicate
    project = Project.find(params[:id])
    authorize project
    copy = project.duplicate_for(current_user)
    redirect_to copy, notice: t("project_management.flashes.duplicated"), status: :see_other
  end

  # The order is placed with the supplier the contract was awarded to: the project is done, the To do goes quiet
  def place_order
    project = Project.find(params[:id])
    authorize project
    project.place_order!
    redirect_back_or_to project, notice: t("close_order.flash.placed"), status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_back_or_to project, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  def reopen_order
    project = Project.find(params[:id])
    authorize project
    project.reopen_order!
    redirect_back_or_to project, notice: t("close_order.flash.reopened"), status: :see_other
  end

  # Put a finished project away (out of the lists and the To do), or bring it back
  def archive
    project = Project.find(params[:id])
    authorize project
    project.archive!
    redirect_to projects_path, notice: t("project_archive.flash.archived", title: project.title), status: :see_other
  end

  def unarchive
    project = Project.find(params[:id])
    authorize project
    project.unarchive!
    redirect_to project, notice: t("project_archive.flash.unarchived"), status: :see_other
  end

  private

  def deletion_refused(project)
    redirect_to project_path(project), alert: t("safe_deletion.refused"), status: :see_other
  end

  def project_params
    params.require(:project).permit(:title, :scope, :client_name, :client_area, :erp_rfq,
                                    :budget_amount, :budget_currency, :materials_text,
                                    exchange_rates: {})
  end

  def created_notice
    count = @project.items.size
    count.positive? ? t("flashes.projects.created_with_materials", count: count) : t("flashes.projects.created_empty")
  end
end
