require "test_helper"

class ApproverReminderJobTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user
    @approver = create_user(role: "approver")
    @other_approver = create_user(role: "approver")
    @project = create_ready_project(user: @buyer)
  end

  def submit_and_age!(**options)
    approval = @project.submit_for_approval!(**options)
    approval.update!(created_at: 4.days.ago)
    approval
  end

  test "nudges the waiting approver and copies the owner" do
    submit_and_age!(approver: @approver)

    ApproverReminderJob.perform_now

    nudge = Notification.where(kind: "approver_overdue").last
    assert_equal @approver, nudge.user
    copy = Notification.where(kind: "approver_overdue_owner").last
    assert_equal @buyer, copy.user
    assert_equal @approver, copy.actor
  end

  test "running twice never creates duplicates" do
    submit_and_age!(approver: @approver)
    ApproverReminderJob.perform_now

    assert_no_difference -> { Notification.where(kind: %w[approver_overdue approver_overdue_owner]).count } do
      ApproverReminderJob.perform_now
    end
  end

  test "a fresh submission is left alone" do
    @project.submit_for_approval!(approver: @approver)

    assert_no_difference -> { Notification.where(kind: %w[approver_overdue approver_overdue_owner]).count } do
      ApproverReminderJob.perform_now
    end
  end

  test "a decided submission is left alone" do
    approval = submit_and_age!(approver: @approver)
    approval.decide!(decision: "approved")

    assert_no_difference -> { Notification.where(kind: %w[approver_overdue approver_overdue_owner]).count } do
      ApproverReminderJob.perform_now
    end
  end

  test "in a parallel circuit every waiting approver is nudged" do
    submit_and_age!(approvers: [@approver, @other_approver], circuit: "parallel")

    ApproverReminderJob.perform_now

    users = Notification.where(kind: "approver_overdue").map(&:user)
    assert_includes users, @approver
    assert_includes users, @other_approver
  end

  test "in a sequential circuit only the approver whose turn it is is nudged" do
    submit_and_age!(approvers: [@approver, @other_approver], circuit: "sequential")

    ApproverReminderJob.perform_now

    users = Notification.where(kind: "approver_overdue").map(&:user)
    assert_equal [@approver], users
  end
end
