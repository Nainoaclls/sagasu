# Recurring task (config/recurring.yml): a week after an order was placed, if the buyer has still not rated the
# suppliers that were awarded it, one reminder is left under the bell. Only one per project, ever (the buyer is
# not nagged), none for a project put away, and none once the order is too old to matter.
class ReviewReminderJob < ApplicationJob
  REMIND_AFTER = 7.days
  GIVE_UP_AFTER = 60.days

  def perform
    Project.unarchived.where(closed_at: GIVE_UP_AFTER.ago..REMIND_AFTER.ago).includes(:user).find_each do |project|
      next if project.suppliers_to_review.empty?
      next if Notification.review_reminder.exists?(user: project.user, project: project)

      Notification.create!(user: project.user, project: project, kind: :review_reminder)
    end
  end
end
