# A finished project can be put away: out of the lists and the To do, but nothing is lost (it can come back).
class AddArchivedAtToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :archived_at, :datetime
    add_index :projects, :archived_at
  end
end
