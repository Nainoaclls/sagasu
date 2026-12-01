require "test_helper"

class DecisionReminderJobTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user
    @approver = create_user(role: "approver")
    @project = create_ready_project(user: @buyer)
  end

  test "reminds the buyer two days before the decision date" do
    @project.submit_for_approval!(approver: @approver, due_on: Date.current + 2)

    assert_difference -> { Notification.where(kind: "decision_reminder").count }, 1 do
      DecisionReminderJob.perform_now
    end
    assert_equal @buyer, Notification.where(kind: "decision_reminder").last.user
  end

  test "reminds again the day before, still as one notification" do
    @project.submit_for_approval!(approver: @approver, due_on: Date.current + 1)

    assert_difference -> { Notification.where(kind: "decision_reminder").count }, 1 do
      DecisionReminderJob.perform_now
    end
  end

  test "running twice never creates a second notification" do
    @project.submit_for_approval!(approver: @approver, due_on: Date.current + 2)
    DecisionReminderJob.perform_now

    assert_no_difference -> { Notification.where(kind: "decision_reminder").count } do
      DecisionReminderJob.perform_now
    end
  end

  test "a decision date further away is left alone" do
    @project.submit_for_approval!(approver: @approver, due_on: Date.current + 4)

    assert_no_difference -> { Notification.count } do
      DecisionReminderJob.perform_now
    end
  end

  test "a decided submission is left alone" do
    approval = @project.submit_for_approval!(approver: @approver, due_on: Date.current + 2)
    approval.decide!(decision: "approved")

    assert_no_difference -> { Notification.where(kind: "decision_reminder").count } do
      DecisionReminderJob.perform_now
    end
  end
end
