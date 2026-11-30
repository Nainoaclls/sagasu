class CreateApprovalSteps < ActiveRecord::Migration[8.1]
  def change
    create_table :approval_steps do |t|
      t.references :approval, null: false, foreign_key: true
      t.references :approver, null: false, foreign_key: { to_table: :users }
      t.integer :position, null: false, default: 0
      t.string :status, null: false, default: "pending"
      t.text :comment
      t.datetime :decided_at

      t.timestamps
    end
    add_index :approval_steps, [:approval_id, :approver_id], unique: true
    add_index :approval_steps, [:approval_id, :position]

    # Every approval that predates the circuit gets one step for its single approver.
    reversible do |dir|
      dir.up do
        execute <<~SQL
          INSERT INTO approval_steps (approval_id, approver_id, position, status, comment, decided_at, created_at, updated_at)
          SELECT id, approver_id, 0,
                 CASE status WHEN 'approved' THEN 'approved' WHEN 'returned' THEN 'returned'
                             WHEN 'withdrawn' THEN 'skipped' ELSE 'pending' END,
                 comment, decided_at, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
          FROM approvals
        SQL
      end
    end
  end
end
