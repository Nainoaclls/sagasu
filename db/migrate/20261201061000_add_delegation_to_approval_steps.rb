class AddDelegationToApprovalSteps < ActiveRecord::Migration[8.1]
  def change
    # A step handed over to a colleague keeps who it came from and when (the history of the circuit)
    add_reference :approval_steps, :delegated_from, foreign_key: { to_table: :users }, null: true
    add_column :approval_steps, :delegated_at, :datetime
  end
end
