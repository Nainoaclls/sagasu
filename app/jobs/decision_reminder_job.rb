# Recurring task (config/recurring.yml): reminds the buyer that a decision date they set on a pending
# submission is DAYS_AHEAD away, then again the day before (the same unread notification is refreshed).
class DecisionReminderJob < ApplicationJob
  # The buyer hears about the date this many days ahead, and again at one day
  DAYS_AHEAD = 2

  def perform
    window = (Date.current + 1)..(Date.current + DAYS_AHEAD)
    Approval.pending.where(decision_due_on: window).includes(:project).find_each do |approval|
      Notification.notify_coalesced!(user: approval.project.user, project: approval.project,
                                     kind: :decision_reminder)
    end
  end
end
