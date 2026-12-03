# Recurring task (config/recurring.yml): nudges the buyer about suppliers whose RFQ invitation went out
# FOLLOW_UP_AFTER ago without an answer and without a reminder since. The job never contacts a supplier
# itself: it leaves one coalesced notification, and the buyer sends the reminder by hand from the
# invitations page (mailto/Gmail link or copy button). Two days before the due date, the suppliers still silent
# make one more warning (supplier_deadline): the last moment for a reminder.
class SupplierFollowupJob < ApplicationJob
  # An invitation is due for a follow-up once it is this old and no reminder was sent since
  FOLLOW_UP_AFTER = 3.days

  def perform
    # A project put away asks nothing of the buyer
    Approval.approved.joins(:project).merge(Project.unarchived).includes(:project).find_each do |approval|
      tracking = RfqTracking.new(approval)
      next if tracking.unanswered.empty?

      project = approval.project
      if tracking.due_soon?
        deadline_warning(approval, project)
      elsif tracking.unanswered.any? { |row| followup_due?(row.invitation) }
        Notification.notify_coalesced!(user: project.user, project: project, kind: :supplier_followup)
      end
    end
  end

  private

  def followup_due?(invitation)
    invitation.sent_at < FOLLOW_UP_AFTER.ago &&
      (invitation.reminded_at.nil? || invitation.reminded_at < FOLLOW_UP_AFTER.ago)
  end

  # Close to the due date, suppliers still silent: one warning per submission, read or not
  def deadline_warning(approval, project)
    since = (approval.rfq_due_on - RfqTracking::DUE_SOON).beginning_of_day
    return if Notification.supplier_deadline.exists?(user: project.user, project: project, created_at: since..)

    Notification.notify_coalesced!(user: project.user, project: project, kind: :supplier_deadline)
  end
end
