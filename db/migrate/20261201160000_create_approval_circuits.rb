# A circuit the buyer uses again and again (who approves, in which order, in parallel or in sequence), saved under
# a name of their own so that it does not have to be picked again for every project.
class CreateApprovalCircuits < ActiveRecord::Migration[8.1]
  def change
    create_table :approval_circuits do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.string :circuit, null: false, default: "parallel"
      t.bigint :approver_ids, array: true, null: false, default: []
      t.timestamps
    end
    add_index :approval_circuits, "user_id, lower(name)", unique: true, name: "index_approval_circuits_on_user_and_lower_name"
  end
end