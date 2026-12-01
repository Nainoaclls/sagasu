require "test_helper"

class SupplierFollowupJobTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user
    @approver = create_user(role: "approver")
    @project = create_ready_project(user: @buyer)
    @approval = @project.submit_for_approval!(approver: @approver)
    @supplier = @project.item_groups.first.group_suppliers.first.supplier
  end

  def approve!
    @approval.decide!(decision: "approved")
  end

  def send_invitation!(sent_at: 4.days.ago, **attributes)
    @approval.rfq_invitations.create!({ supplier: @supplier, sent_at: sent_at }.merge(attributes))
  end

  test "notifies the buyer once an old invitation has no answer" do
    approve!
    send_invitation!

    assert_difference -> { Notification.where(kind: "supplier_followup").count }, 1 do
      SupplierFollowupJob.perform_now
    end
    notification = Notification.where(kind: "supplier_followup").last
    assert_equal @buyer, notification.user
    assert_equal @project, notification.project
  end

  test "running twice never creates a second notification" do
    approve!
    send_invitation!
    SupplierFollowupJob.perform_now

    assert_no_difference -> { Notification.where(kind: "supplier_followup").count } do
      SupplierFollowupJob.perform_now
    end
  end

  test "a fresh invitation is left alone" do
    approve!
    send_invitation!(sent_at: 1.day.ago)

    assert_no_difference -> { Notification.count } do
      SupplierFollowupJob.perform_now
    end
  end

  test "a recently reminded supplier is left alone" do
    approve!
    send_invitation!(reminded_at: 1.day.ago)

    assert_no_difference -> { Notification.count } do
      SupplierFollowupJob.perform_now
    end
  end

  test "a supplier who answered or declined is left alone" do
    approve!
    send_invitation!
    Offer.create!(approval: @approval, supplier: @supplier)

    assert_no_difference -> { Notification.count } do
      SupplierFollowupJob.perform_now
    end
  end

  test "nothing while the submission is not approved yet" do
    send_invitation!

    assert_no_difference -> { Notification.count } do
      SupplierFollowupJob.perform_now
    end
  end
end
