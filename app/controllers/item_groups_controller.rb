class ItemGroupsController < ApplicationController
  include ProjectWorkspace
  include AiRateLimit

  limit_ai_requests only: %i[generate suggest_suppliers]

  before_action :set_project, only: %i[generate suggest_suppliers create apply_proposal dismiss_proposal]

  # Story 7 for the whole bidder list at once: one AI run per group (skipping those already searching),
  # each run by its own SuggestSuppliersJob so the groups fill in as their answers arrive
  def suggest_suppliers
    authorize GroupSupplier.new(item_group: ItemGroup.new(project: @project)), :suggest?
    return respond_with_workspace(@project, alert: t("suggest_all.no_groups")) if @project.item_groups.empty?

    groups = @project.item_groups.where.not(id: @project.suggesting_group_ids).to_a
    return respond_with_workspace(@project, alert: t("suggest_all.already")) if groups.empty?

    AiRun.transaction do
      groups.each do |group|
        run = @project.ai_runs.create!(user: current_user, kind: :supplier_suggestion, item_group: group)
        SuggestSuppliersJob.perform_later(run)
      end
    end
    respond_with_workspace(@project, notice: t("suggest_all.started", count: groups.size))
  end

  # Story 5: AI grouping (replaces the current groups), run in the background by GroupItemsJob
  def generate
    authorize ItemGroup.new(project: @project)
    return respond_with_workspace(@project, alert: t("flashes.item_groups.need_materials")) if @project.items.empty?
    if @project.grouping_in_progress?
      return respond_with_workspace(@project,
                                    alert: t("flashes.item_groups.already_grouping"))
    end

    # Same transaction: if the job can't be queued, no "running" run is left behind
    AiRun.transaction { GroupItemsJob.perform_later(@project.ai_runs.create!(user: current_user, kind: :grouping)) }
    respond_with_workspace(@project, notice: t("flashes.item_groups.grouping_started"))
  end

  # A regrouping only proposes: the buyer reviews the groups, then applies them (they replace the current ones)
  def apply_proposal
    authorize ItemGroup.new(project: @project)
    run = @project.ai_runs.grouping.proposal_pending.find(params[:run_id])
    begin
      Ai::ItemGrouper.new(project: @project, user: current_user).apply_proposal!(run)
      respond_with_workspace(@project, notice: t("grouping_proposal.flash.applied", count: @project.item_groups.count))
    rescue Ai::ItemGrouper::StaleProposal
      run.update!(proposal_state: :dismissed)
      respond_with_workspace(@project, alert: t("grouping_proposal.flash.stale"))
    end
  end

  def dismiss_proposal
    authorize ItemGroup.new(project: @project)
    @project.ai_runs.grouping.proposal_pending.find(params[:run_id]).update!(proposal_state: :dismissed)
    respond_with_workspace(@project, notice: t("grouping_proposal.flash.dismissed"))
  end

  # Story 6: add a group by hand
  def create
    item_group = ItemGroup.new(item_group_params.merge(project: @project))
    authorize item_group

    if item_group.save
      respond_with_workspace(@project, notice: t("flashes.item_groups.added", title: item_group.title))
    else
      respond_with_workspace(@project, alert: item_group.errors.full_messages.to_sentence)
    end
  end

  # Story 6: rename form, loaded into the group's title Turbo Frame (edit in place)
  def edit
    @item_group = ItemGroup.find(params[:id])
    authorize @item_group
  end

  # Story 6: rename or describe a group
  def update
    item_group = ItemGroup.find(params[:id])
    authorize item_group

    if item_group.update(item_group_params)
      respond_with_workspace(item_group.project, notice: t("flashes.item_groups.renamed"))
    else
      respond_with_workspace(item_group.project, alert: item_group.errors.full_messages.to_sentence)
    end
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
  end

  def item_group_params
    params.require(:item_group).permit(:title, :description)
  end
end
