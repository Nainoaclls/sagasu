require "test_helper"

# The approval circuit: several approvers, deciding all at once (parallel) or one after
# the other (sequential). Withdrawal and notifications keep working for every approver.
class ApprovalCircuitTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @first = create_user(role: "approver", name: "Kenji Approver")
    @second = create_user(role: "approver", name: "Marie Approver")
    @project = create_ready_project(user: @buyer)
  end

  def submit(approvers:, circuit: "parallel")
    post project_approvals_path(@project),
         params: { approval: { approver_ids: approvers.map(&:id), circuit: circuit } }
    @project.reload
    @project.pending_approval_record
  end

  test "the send form offers several approvers and the circuit choice" do
    sign_in_as @buyer
    get project_path(@project)

    assert_select "select[name=?][multiple]", "approval[approver_ids][]"
    assert_select "input[type=radio][name=?][value=parallel][checked]", "approval[circuit]"
    assert_select "input[type=radio][name=?][value=sequential]", "approval[circuit]"
  end

  test "the send form renders the circuit choice in French and Japanese" do
    sign_in_as @buyer

    get locale_path("fr")
    get project_path(@project)
    assert_select "legend", text: /Circuit d.approbation/

    get locale_path("ja")
    get project_path(@project)
    assert_select "legend", text: /承認フロー/
  end

  test "parallel: every approver is notified at once and the order of decisions does not matter" do
    sign_in_as @buyer
    assert_difference -> { Notification.where(kind: "submitted").count }, 2 do
      approval = submit(approvers: [@first, @second])
    end
    approval = @project.pending_approval_record
    assert approval.parallel?
    assert_equal %w[pending pending], approval.steps.map(&:status)

    approval.decide_step!(approver: @second, decision: :approved)
    assert approval.reload.pending?, "one approval out of two is not enough"
    assert @project.reload.pending_approval?

    assert_difference -> { Notification.where(user: @buyer, kind: "approved").count }, 1 do
      approval.decide_step!(approver: @first, decision: :approved)
    end
    assert approval.reload.approved?
    assert @project.reload.approved?
  end

  test "sequential: only the current approver can decide, each approval wakes the next" do
    sign_in_as @buyer
    assert_difference -> { Notification.where(kind: "submitted").count }, 1 do
      submit(approvers: [@first, @second], circuit: "sequential")
    end
    approval = @project.pending_approval_record
    assert approval.sequential?
    assert_equal %w[pending waiting], approval.steps.map(&:status)

    sign_in_as @second
    patch approval_path(approval), params: { approval: { status: "approved" } }
    assert approval.steps.find_by(approver: @second).reload.waiting?, "the second approver cannot jump the queue"

    assert_difference -> { Notification.where(user: @second, kind: "submitted").count }, 1 do
      approval.decide_step!(approver: @first, decision: :approved)
    end
    assert approval.steps.find_by(approver: @second).reload.pending?

    sign_in_as @second
    patch approval_path(approval), params: { approval: { status: "approved" } }
    assert approval.reload.approved?
    assert @project.reload.approved?
  end

  test "sequential: the buyer's pick order sets the steps order" do
    sign_in_as @buyer
    approval = submit(approvers: [@second, @first], circuit: "sequential")

    assert_equal [@second.id, @first.id], approval.steps.map(&:approver_id)
  end

  test "a return by any approver ends the circuit and skips the other steps" do
    sign_in_as @buyer
    approval = submit(approvers: [@first, @second], circuit: "parallel")

    assert_difference -> { Notification.where(user: @buyer, kind: "returned").count }, 1 do
      approval.decide_step!(approver: @second, decision: :returned, comment: "Add a Chiba supplier")
    end
    approval.reload
    assert approval.returned?
    assert_equal "skipped", approval.steps.find_by(approver: @first).status
    assert @project.reload.returned?
    assert @project.editable?
  end

  test "withdrawing a circuit skips every open step and notifies every approver" do
    sign_in_as @buyer
    approval = submit(approvers: [@first, @second], circuit: "sequential")
    approval.decide_step!(approver: @first, decision: :approved)

    assert_difference -> { Notification.where(kind: "withdrawn").count }, 2 do
      patch withdraw_approval_path(approval)
    end
    approval.reload
    assert approval.withdrawn?
    assert_equal %w[approved skipped], approval.steps.map(&:status)
    assert @project.reload.draft?
  end

  test "the buyer gets one flash per decided step until the circuit completes" do
    sign_in_as @buyer
    approval = submit(approvers: [@first, @second], circuit: "parallel")

    sign_in_as @first
    patch approval_path(approval), params: { approval: { status: "approved" } }
    follow_redirect!
    assert_includes response.body, "still waits"

    sign_in_as @second
    patch approval_path(approval), params: { approval: { status: "approved" } }
    follow_redirect!
    assert_includes response.body, "approved"
  end

  test "the timeline shows each decided step and names the approver who returned" do
    sign_in_as @buyer
    approval = submit(approvers: [@first, @second], circuit: "sequential")
    approval.decide_step!(approver: @first, decision: :approved)
    approval.decide_step!(approver: @second, decision: :returned, comment: "Redo the list")

    get project_activity_path(@project)
    assert_select ".sg-activity-item", text: /Kenji Approver approved their step/
    assert_select ".sg-activity-item", text: /Marie Approver returned the bidder list/
  end

  test "the buyer's screens name every approver, and the one who returned" do
    sign_in_as @buyer
    approval = submit(approvers: [@first, @second], circuit: "parallel")

    get project_path(@project)
    assert_select ".sg-banner strong", text: /Waiting for Kenji Approver and Marie Approver/

    approval.decide_step!(approver: @second, decision: :returned, comment: "Redo the list")

    get project_path(@project)
    assert_select ".sg-banner strong", text: /Marie Approver returned the list/
    get projects_path
    assert_select ".sg-todo-item", text: /returned by Marie Approver/
    assert_select ".sg-activity-item", text: /Marie Approver/ # dashboard activity card
  end

  test "an approved circuit says who approved" do
    sign_in_as @buyer
    approval = submit(approvers: [@first, @second], circuit: "sequential")
    approval.decide_step!(approver: @first, decision: :approved)
    approval.decide_step!(approver: @second, decision: :approved)

    get project_path(@project)
    assert_select ".sg-banner strong", text: /Approved by Kenji Approver and Marie Approver/
  end

  test "in sequence the waiting banner names only the approver whose turn it is" do
    sign_in_as @buyer
    approval = submit(approvers: [@first, @second], circuit: "sequential")

    get project_path(@project)
    assert_select ".sg-banner strong", text: /Waiting for Kenji Approver\z/

    approval.decide_step!(approver: @first, decision: :approved)
    get project_path(@project)
    assert_select ".sg-banner strong", text: /Waiting for Marie Approver\z/
  end

  test "deciding_approver falls back to the first approver of an approval without steps" do
    sign_in_as @buyer
    approval = submit(approvers: [@first])
    approval.steps.destroy_all

    assert_equal @first, approval.reload.deciding_approver
    assert_equal "Kenji Approver", approval.waiting_for_names
    assert_equal "Kenji Approver", approval.approver_names
  end
end
