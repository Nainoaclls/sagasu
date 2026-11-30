class AddClosedAtToProjects < ActiveRecord::Migration[8.1]
  def change
    # The order is placed once the contract is awarded: not a status (the project stays approved), a date
    add_column :projects, :closed_at, :datetime
  end
end
