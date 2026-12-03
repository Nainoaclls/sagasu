# Recurring task (config/recurring.yml): warns the buyer when a supplier on one of their open bidder lists has a
# certificate that expired or will expire within Homologation::EXPIRING_WITHIN. One coalesced notification per
# project, and only for news: nothing new is left while the latest warning is younger than the latest change
# (a certificate turns "expiring" EXPIRING_WITHIN before its end, and "expired" on that day).
class CertificateAlertJob < ApplicationJob
  def perform
    Project.unarchived.where(closed_at: nil)
           .includes(:user, item_groups: { group_suppliers: { supplier: :homologations } })
           .find_each do |project|
      issues = project.certificate_issues
      next if issues.empty? || already_told?(project, issues.keys)

      Notification.notify_coalesced!(user: project.user, project: project, kind: :certificate_alert)
    end
  end

  private

  def already_told?(project, suppliers)
    Notification.certificate_alert.where(user: project.user, project: project)
                .exists?(created_at: latest_change(suppliers).beginning_of_day..)
  end

  def latest_change(suppliers)
    suppliers.flat_map(&:homologations).filter_map do |homologation|
      case homologation.state
      when :expired then homologation.expires_on
      when :expiring then homologation.expires_on - Homologation::EXPIRING_WITHIN
      end
    end.max
  end
end
