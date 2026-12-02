require "test_helper"

class ReviewReminderJobTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user
    @approver = create_user(role: "approver")
    @project = create_ready_project(user: @buyer)
    @project.update!(budget_amount: 1_000_000, budget_currency: "JPY")
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    @supplier = @project.selected_group_suppliers.first.supplier
    @approval.offers.create!(supplier: @supplier, price: 250_000, currency: "JPY", lead_time_days: 9).award!
  end

  def order_placed(days_ago)
    @project.reload.place_order!
    @project.update_columns(closed_at: days_ago.days.ago)
  end

  def reminders
    Notification.where(kind: "review_reminder")
  end

  test "a week after the order, an unrated supplier means one reminder" do
    order_placed(8)

    assert_difference -> { reminders.count }, 1 do
      ReviewReminderJob.perform_now
    end
    assert_equal @buyer, reminders.last.user
  end

  test "running again never reminds twice" do
    order_placed(8)
    ReviewReminderJob.perform_now

    assert_no_difference -> { reminders.count } do
      ReviewReminderJob.perform_now
    end
  end

  test "too soon, too late, rated or put away: no reminder" do
    order_placed(3)
    assert_no_difference(-> { reminders.count }) { ReviewReminderJob.perform_now }

    @project.update_columns(closed_at: 90.days.ago)
    assert_no_difference(-> { reminders.count }) { ReviewReminderJob.perform_now }

    @project.update_columns(closed_at: 8.days.ago)
    Review.create!(user: @buyer, supplier: @supplier, rating: 5, comment: "Great")
    assert_no_difference(-> { reminders.count }) { ReviewReminderJob.perform_now }
  end

  test "a project put away is left alone" do
    order_placed(8)
    @project.update_columns(archived_at: Time.current)

    assert_no_difference -> { reminders.count } do
      ReviewReminderJob.perform_now
    end
  end

  test "it is on the daily schedule" do
    schedule = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")

    assert_equal "ReviewReminderJob", schedule.dig("review_reminder", "class")
  end
end
