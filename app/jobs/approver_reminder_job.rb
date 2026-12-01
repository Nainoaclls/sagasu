# Recurring task (config/recurring.yml): a submission waiting for a decision for OVERDUE_AFTER nudges
# every approver whose step can be decided now, with a copy to the project owner naming the first of them.
class ApproverReminderJob < ApplicationJob
  # A pending submission is late once it has waited this long
  OVERDUE_AFTER = 3.days

  def perform
    Approval.pending.where(created_at: ...OVERDUE_AFTER.ago).includes(:project, :steps).find_each do |approval|
      approvers = approval.actionable_steps.map(&:approver)
      next if approvers.empty?

      approvers.each do |approver|
        Notification.notify_coalesced!(user: approver, project: approval.project, kind: :approver_overdue)
      end
      Notification.notify_coalesced!(user: approval.project.user, project: approval.project,
                                     kind: :approver_overdue_owner, actor: approvers.first)
    end
  end
end
