require "test_helper"

# A regrouping only proposes: the buyer reviews the groups, then applies or dismisses them.
class GroupingProposalTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_ready_project(user: @buyer) # one group "Masonry" with a chosen supplier
    sign_in_as @buyer
  end

  def regroup
    perform_enqueued_jobs { post generate_project_item_groups_path(@project), as: :turbo_stream }
    @project.reload
  end

  test "the first grouping still applies at once" do
    empty = create_project(user: @buyer)

    perform_enqueued_jobs { post generate_project_item_groups_path(empty), as: :turbo_stream }

    assert_operator empty.reload.item_groups.count, :>=, 1
    assert_nil empty.pending_grouping_proposal
  end

  test "regrouping leaves the groups alone and shows a proposal to review" do
    groups = @project.item_groups.pluck(:id, :title)

    regroup

    assert_equal groups, @project.item_groups.reload.pluck(:id, :title)
    proposal = @project.pending_grouping_proposal
    assert proposal
    get project_path(@project)
    assert_select "#grouping_proposal", text: /Proposed groups/
    assert_select "#grouping_proposal form[action=?]", apply_proposal_project_item_groups_path(@project)
    assert_select "#grouping_proposal form[action=?]", dismiss_proposal_project_item_groups_path(@project)
    assert_select "#grouping_proposal", text: /Nothing changes until you apply/
    assert_select "#next_action h2", text: "Review the proposed groups"
  end

  test "the regroup button asks nothing any more, since it only proposes" do
    get project_path(@project)

    assert_select "form[action=?][data-turbo-confirm]", generate_project_item_groups_path(@project), 0
  end

  test "applying replaces the groups, drops the suppliers chosen in them, and says so beforehand" do
    regroup
    get project_path(@project)
    assert_select "#grouping_proposal", text: /1 supplier already chosen in your groups would be removed/
    assert_select "#grouping_proposal form[data-turbo-confirm]", 1

    run = @project.pending_grouping_proposal
    post apply_proposal_project_item_groups_path(@project), params: { run_id: run.id }, as: :turbo_stream

    assert_response :success
    assert run.reload.proposal_applied?
    assert_equal run.proposed_groups.size, @project.item_groups.reload.count
    assert_equal 0, @project.selected_suppliers_count
    assert_nil @project.pending_grouping_proposal
    assert_select "turbo-stream[action=append][target=toasts]", text: /groups? applied/
  end

  test "dismissing keeps the groups and the proposal disappears" do
    regroup
    groups = @project.item_groups.pluck(:id).sort
    run = @project.pending_grouping_proposal

    post dismiss_proposal_project_item_groups_path(@project), params: { run_id: run.id }, as: :turbo_stream

    assert run.reload.proposal_dismissed?
    assert_equal groups, @project.item_groups.reload.pluck(:id).sort
    assert_nil @project.pending_grouping_proposal
    assert_select "turbo-stream[action=append][target=toasts]", text: /groups are unchanged/
  end

  test "a proposal made for other materials is refused, not applied" do
    regroup
    run = @project.pending_grouping_proposal
    @project.items.create!(description: "Cable tray", quantity: 5, unit_of_measure: "m")
    groups = @project.item_groups.pluck(:id).sort

    post apply_proposal_project_item_groups_path(@project), params: { run_id: run.id }, as: :turbo_stream

    assert_select "turbo-stream[action=append][target=toasts]", text: /materials changed since this proposal/
    assert_equal groups, @project.item_groups.reload.pluck(:id).sort
    assert run.reload.proposal_dismissed?
  end

  test "only the owner of an editable project can decide" do
    regroup
    run = @project.pending_grouping_proposal

    sign_in_as create_user(role: "approver", name: "Kenji Approver")
    post apply_proposal_project_item_groups_path(@project), params: { run_id: run.id }, as: :turbo_stream
    post dismiss_proposal_project_item_groups_path(@project), params: { run_id: run.id }, as: :turbo_stream
    assert run.reload.proposal_pending?

    sign_in_as @buyer
    @project.submit_for_approval!(approver: create_user(role: "approver"))
    post apply_proposal_project_item_groups_path(@project), params: { run_id: run.id }, as: :turbo_stream
    assert run.reload.proposal_pending?, "locked while the approver decides"
  end

  test "the proposal is translated" do
    regroup

    get locale_path("fr")
    get project_path(@project)
    assert_select "#grouping_proposal", text: /Groupes proposés/
    assert_select "#grouping_proposal button", text: /Appliquer ces groupes/

    get locale_path("ja")
    get project_path(@project)
    assert_select "#grouping_proposal", text: /提案されたグループ/
  end
end
