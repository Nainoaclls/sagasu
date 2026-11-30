require "test_helper"

# An approver hands their decision to a colleague (once); the circuit keeps who it came from.
class DelegationTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @kenji = create_user(role: "approver", name: "Kenji Approver")
    @hiroshi = create_user(role: "approver", name: "Hiroshi Approver")
    @marie = create_user(role: "approver", name: "Marie Approver")
    @project = create_ready_project(user: @buyer)
  end

  def submit(approvers: [@kenji], circuit: "parallel")
    @project.submit_for_approval!(approvers: approvers, circuit: circuit)
  end

  def delegate(from, to, approval)
    sign_in_as from
    patch delegate_approval_path(approval), params: { delegate_to: to&.id }
  end

  test "the approver whose turn it is sees the box, with colleagues who are not in the circuit" do
    approval = submit(approvers: [@kenji, @hiroshi])
    sign_in_as @kenji

    get project_path(@project)

    assert_select "details summary", text: /Hand this decision to a colleague/
    assert_select "select[name=delegate_to] option", 1
    assert_select "select[name=delegate_to] option[value=?]", @marie.id.to_s
    assert_equal 2, approval.steps.count
  end

  test "handing over moves the step, keeps its place and tells the others" do
    approval = submit
    delegate(@kenji, @marie, approval)

    assert_redirected_to approvals_path
    step = approval.reload.steps.first
    assert_equal [@marie, @kenji, "pending", 0], [step.approver, step.delegated_from, step.status, step.position]
    assert step.delegated_at.present?
    assert_equal @marie, approval.approver, "the first approver pointer follows the first step"
    assert_equal 1, @marie.notifications.submitted.where(project: @project).count
    assert_equal [@kenji], @buyer.notifications.delegated.map(&:actor)
  end

  test "the colleague decides, the delegator is out" do
    approval = submit
    delegate(@kenji, @marie, approval)

    sign_in_as @kenji
    get project_path(@project)
    assert_redirected_to projects_path

    sign_in_as @marie
    get project_path(@project)
    assert_select ".sg-decision"
    patch approval_path(approval), params: { approval: { status: "approved" } }
    assert approval.reload.approved?
    assert @project.reload.approved?
  end

  test "in a parallel circuit the other approvers' steps stay as they were" do
    approval = submit(approvers: [@kenji, @hiroshi])
    delegate(@kenji, @marie, approval)

    assert_equal [@marie, @hiroshi], approval.reload.steps.map(&:approver)
    assert_equal %w[pending pending], approval.steps.map(&:status)
  end

  test "in a sequence only the approver whose turn it is can hand over" do
    approval = submit(approvers: [@kenji, @hiroshi], circuit: "sequential")
    sign_in_as @hiroshi
    get project_path(@project)
    assert_select "details summary", text: /Hand this decision/, count: 0

    delegate(@hiroshi, @marie, approval)
    assert_equal @hiroshi, approval.reload.steps.last.approver

    approval.decide_step!(approver: @kenji, decision: :approved)
    sign_in_as @hiroshi
    get project_path(@project)
    assert_select "details summary", text: /Hand this decision/
  end

  test "a decision is handed over once" do
    approval = submit
    delegate(@kenji, @marie, approval)
    sign_in_as @marie
    get project_path(@project)
    assert_select "details summary", text: /Hand this decision/, count: 0

    delegate(@marie, @hiroshi, approval)
    assert_equal @marie, approval.reload.steps.first.approver
  end

  test "it cannot go to a member of the circuit, a buyer, someone unknown" do
    approval = submit(approvers: [@kenji, @hiroshi])

    [@hiroshi, @buyer, nil].each do |target|
      delegate(@kenji, target, approval)
      assert_redirected_to project_path(@project)
      assert_equal @kenji, approval.reload.steps.first.approver
    end
    assert_equal 0, @buyer.notifications.delegated.count
  end

  test "only an approver of a pending approval, on their own step" do
    approval = submit
    sign_in_as @marie
    patch delegate_approval_path(approval), params: { delegate_to: @hiroshi.id }
    assert_redirected_to projects_path
    assert_equal @kenji, approval.reload.steps.first.approver

    approval.decide_step!(approver: @kenji, decision: :approved)
    delegate(@kenji, @marie, approval)
    assert_equal @kenji, approval.reload.steps.first.approver
  end

  test "the Conversation tells it, and the submission still names who it was sent to" do
    approval = submit
    delegate(@kenji, @marie, approval)

    sign_in_as @buyer
    get project_activity_path(@project)

    assert_select ".sg-activity-item", text: /Kenji Approver handed the decision over to Marie Approver/
    assert_select ".sg-activity-item", text: /sent the bidder list to Kenji Approver/
  end

  test "the buyer's bell and screens name the colleague now waited for" do
    approval = submit
    delegate(@kenji, @marie, approval)

    sign_in_as @buyer
    get notifications_path
    assert_select ".sg-notifications li", text: /Kenji Approver handed the decision on/
    get project_path(@project)
    assert_select ".sg-banner strong", text: /Waiting for Marie Approver/
  end

  test "withdrawing afterwards reaches the colleague, not the delegator" do
    approval = submit
    delegate(@kenji, @marie, approval)
    sign_in_as @buyer

    patch withdraw_approval_path(approval)

    assert_equal 1, @marie.notifications.withdrawn.count
    assert_equal 0, @kenji.notifications.withdrawn.count
  end

  test "the box is translated" do
    submit
    sign_in_as @kenji

    get locale_path("fr")
    get project_path(@project)
    assert_select "details summary", text: /Confier cette décision à un collègue/

    get locale_path("ja")
    get project_path(@project)
    assert_select "details summary", text: /この判断を同僚に任せる/
  end
end
