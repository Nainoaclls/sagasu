# Recurring task (config/recurring.yml): nudges the buyer about suppliers whose RFQ invitation went out
# FOLLOW_UP_AFTER ago without an answer and without a reminder since. The job never contacts a supplier
# itself: it leaves one coalesced notification, and the buyer sends the reminder by hand from the
# invitations page (mailto/Gmail link or copy button).
class SupplierFollowupJob < ApplicationJob
  # An invitation is due for a follow-up once it is this old and no reminder was sent since
  FOLLOW_UP_AFTER = 3.days

  def perform
    # A project put away asks nothing of the buyer
    Approval.approved.joins(:project).merge(Project.unarchived).includes(:project).find_each do |approval|
      due = RfqTracking.new(approval).unanswered.any? { |row| followup_due?(row.invitation) }
      next unless due

      Notification.notify_coalesced!(user: approval.project.user, project: approval.project,
                                     kind: :supplier_followup)
    end
  end

  private

  def followup_due?(invitation)
    invitation.sent_at < FOLLOW_UP_AFTER.ago &&
      (invitation.reminded_at.nil? || invitation.reminded_at < FOLLOW_UP_AFTER.ago)
  end
end
