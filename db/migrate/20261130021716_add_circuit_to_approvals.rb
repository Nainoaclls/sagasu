class AddCircuitToApprovals < ActiveRecord::Migration[8.1]
  def change
    add_column :approvals, :circuit, :string, null: false, default: "parallel"
  end
end
