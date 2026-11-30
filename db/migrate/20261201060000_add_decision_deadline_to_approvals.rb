class AddDecisionDeadlineToApprovals < ActiveRecord::Migration[8.1]
  def change
    # The date the buyer wants a decision by, and the last time the buyer reminded the approvers
    add_column :approvals, :decision_due_on, :date
    add_column :approvals, :reminded_at, :datetime
  end
end
