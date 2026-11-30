require "test_helper"

# A date the buyer wants a decision by, what shows when it passes, and the reminder to the approvers.
class DecisionDeadlineTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @kenji = create_user(role: "approver", name: "Kenji Approver")
    @marie = create_user(role: "approver", name: "Marie Approver")
    @project = create_ready_project(user: @buyer)
  end

  def send_for_approval(due_on: nil, approvers: [@kenji], circuit: "parallel", project: @project)
    sign_in_as project.user
    post project_approvals_path(project), params: { approval: { approver_ids: approvers.map(&:id), circuit: circuit,
                                                                  decision_due_on: due_on&.iso8601 } }
    project.reload.latest_approval
  end

  test "the send form asks for an optional date" do
    sign_in_as @buyer

    get project_path(@project)

    assert_select "form.sg-submit-form input[type=date][name='approval[decision_due_on]']"
  end

  test "the date is kept and shown to the buyer and to the approver" do
    approval = send_for_approval(due_on: Date.current + 5)

    assert_equal Date.current + 5, approval.decision_due_on
    get project_path(@project)
    assert_select ".sg-banner", text: /Decision wanted by/

    sign_in_as @kenji
    get project_path(@project)
    assert_select ".sg-decision", text: /Decision wanted by/
    get approvals_path
    assert_select ".sg-approval", text: /Decision wanted by/
  end

  test "a date in the past is refused, an unreadable one is ignored" do
    assert_no_difference "Approval.count" do
      send_for_approval(due_on: Date.current - 1)
    end
    assert_match(/in the past/, flash[:alert])

    sign_in_as @buyer
    post project_approvals_path(@project), params: { approval: { approver_ids: [@kenji.id], decision_due_on: "tomorrow-ish" } }
    assert_nil @project.reload.latest_approval.decision_due_on
  end

  test "the approver's queue lists the most urgent first" do
    later = create_ready_project(user: @buyer)
    send_for_approval(due_on: Date.current + 9, project: later)
    sooner = create_ready_project(user: @buyer)
    send_for_approval(due_on: Date.current + 2, project: sooner)
    undated = create_ready_project(user: @buyer)
    send_for_approval(project: undated)

    sign_in_as @kenji
    get approvals_path

    titles = css_select(".sg-approval h3 a").map { |a| a["href"] }
    assert_equal [sooner, later, undated].map { |project| project_path(project) }, titles
  end

  test "nothing is late without a date, and nothing before the date passes" do
    approval = send_for_approval
    travel_to(30.days.from_now) { assert_not approval.reload.decision_overdue? }

    dated = send_for_approval(due_on: Date.current + 3, project: create_ready_project(user: @buyer))
    assert_not dated.decision_overdue?
    travel_to(4.days.from_now) do
      assert dated.reload.decision_overdue?
      assert_equal 1, dated.overdue_days
    end
  end

  test "once past, the banner, the queue and the To do row say so" do
    approval = send_for_approval(due_on: Date.current + 1)

    travel_to(4.days.from_now) do
      sign_in_as @buyer
      get project_path(@project)
      assert_select ".sg-banner .badge", text: /3 days overdue/
      get projects_path
      assert_select ".sg-todo-item", text: /is still waiting for Kenji Approver/
      assert_select ".sg-todo-item", text: /3 days overdue/

      sign_in_as @kenji
      get approvals_path
      assert_select ".sg-approval .badge", text: /3 days overdue/
    end
    assert approval.reload.pending?
  end

  test "a decided submission is no longer late" do
    approval = send_for_approval(due_on: Date.current + 1)
    approval.decide_step!(approver: @kenji, decision: :approved)

    travel_to(4.days.from_now) do
      assert_not approval.reload.decision_overdue?
      sign_in_as @buyer
      get projects_path
      assert_select ".sg-todo-item", text: /is still waiting/, count: 0
    end
  end

  test "reminding notifies the approvers who can act now, and dates it" do
    approval = send_for_approval(approvers: [@kenji, @marie], circuit: "sequential")
    sign_in_as @buyer

    assert_difference -> { Notification.reminder.count }, 1 do
      post remind_approval_path(approval)
    end

    assert_redirected_to project_path(@project)
    assert_match(/Reminder sent to Kenji Approver/, flash[:notice])
    assert_equal @buyer, @kenji.notifications.reminder.last.actor
    assert_equal 0, @marie.notifications.reminder.count, "her turn has not come"
    assert approval.reload.reminded_at.present?
  end

  test "in parallel every approver is reminded" do
    approval = send_for_approval(approvers: [@kenji, @marie])
    sign_in_as @buyer

    post remind_approval_path(approval)

    assert_equal [1, 1], [@kenji, @marie].map { |user| user.notifications.reminder.count }
  end

  test "not twice in a day, again after 24 hours" do
    approval = send_for_approval
    sign_in_as @buyer
    post remind_approval_path(approval)

    assert_no_difference -> { Notification.reminder.count } do
      post remind_approval_path(approval)
    end
    assert_match(/already reminded/, flash[:alert])
    get project_path(@project)
    assert_select ".sg-banner", text: /Approvers reminded/
    assert_select ".sg-banner form[action=?]", remind_approval_path(approval), 0

    travel_to(25.hours.from_now) do
      assert_difference -> { Notification.reminder.count }, 1 do
        post remind_approval_path(approval)
      end
    end
  end

  test "only the buyer of a pending submission can remind" do
    approval = send_for_approval
    sign_in_as @kenji
    assert_no_difference -> { Notification.reminder.count } do
      post remind_approval_path(approval)
    end

    sign_in_as @buyer
    approval.decide_step!(approver: @kenji, decision: :approved)
    assert_no_difference -> { Notification.reminder.count } do
      post remind_approval_path(approval)
    end
  end

  test "the reminder reads well on the bell and opens the project" do
    approval = send_for_approval
    sign_in_as @buyer
    post remind_approval_path(approval)

    sign_in_as @kenji
    get notifications_path
    assert_select ".sg-notifications li", text: /Aiko Buyer reminds you to decide on/

    get notification_path(@kenji.notifications.reminder.last)
    assert_redirected_to project_path(@project)
  end

  test "the texts are translated" do
    send_for_approval(due_on: Date.current + 2)

    get locale_path("fr")
    get project_path(@project)
    assert_select ".sg-banner", text: /Décision souhaitée avant le/
    assert_select ".sg-banner button", text: /Relancer Kenji Approver/

    get locale_path("ja")
    get project_path(@project)
    assert_select ".sg-banner", text: /判断の希望日/
  end
end
