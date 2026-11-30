class AddReplyTrackingToRfq < ActiveRecord::Migration[8.1]
  def change
    # The date by which suppliers are asked to answer; the buyer's own marks on each invitation
    add_column :approvals, :rfq_due_on, :date
    add_column :rfq_invitations, :declined_at, :datetime
    add_column :rfq_invitations, :reminded_at, :datetime
  end
end
