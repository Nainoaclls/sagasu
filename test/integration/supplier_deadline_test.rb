require "test_helper"

# Two days before the answers are due, suppliers still silent make one warning: bell, To do, invitations page.
# Sagasu never writes to the suppliers itself; the buyer sends the reminder.
class SupplierDeadlineTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver")
    @project = create_ready_project(user: @buyer)
    @approval = @project.submit_for_approval!(approver: @approver)
    @approval.decide!(decision: "approved")
    @supplier = @project.item_groups.first.group_suppliers.first.supplier
    @approval.rfq_invitations.create!(supplier: @supplier, sent_at: 1.day.ago)
  end

  test "the due date two days away makes one warning, even once read" do
    @approval.update!(rfq_due_on: 2.days.from_now.to_date)

    assert_difference(-> { Notification.supplier_deadline.count }, 1) { SupplierFollowupJob.perform_now }
    Notification.supplier_deadline.update_all(read_at: Time.current)
    assert_no_difference(-> { Notification.supplier_deadline.count }) { SupplierFollowupJob.perform_now }
    assert Notification.supplier_deadline.last.about_invitations?
  end

  test "far from the due date, or once everyone answered, nothing about the deadline" do
    @approval.update!(rfq_due_on: 10.days.from_now.to_date)
    SupplierFollowupJob.perform_now
    assert_equal 0, Notification.supplier_deadline.count

    @approval.update!(rfq_due_on: 1.day.from_now.to_date)
    @approval.offers.create!(supplier: @supplier, price: 1000)
    SupplierFollowupJob.perform_now
    assert_equal 0, Notification.supplier_deadline.count
  end

  test "the home page and the invitations page say how long is left" do
    @approval.update!(rfq_due_on: 1.day.from_now.to_date)
    sign_in_as @buyer

    get projects_path
    assert_select ".sg-todo-item", /are due soon.*1 day left.*1 supplier has not answered/m

    get approval_rfq_invitations_path(@approval)
    assert_select "[role=status]", /Answers are due soon \(1 day left\)/
  end
end
