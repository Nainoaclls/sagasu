class AddOnePendingApprovalPerProjectIndex < ActiveRecord::Migration[8.1]
  def change
    # The model already refuses a second pending approval; the database now does too, so two clicks at the
    # same instant cannot slip through (the submission also takes a row lock on the project).
    add_index :approvals, :project_id, unique: true, where: "status = 'pending'",
                                       name: "index_approvals_one_pending_per_project"
  end
end
