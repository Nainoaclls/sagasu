class AddActiveToSuppliers < ActiveRecord::Migration[8.1]
  def change
    # A supplier the company no longer works with stays on record (history, past bidder lists) but is not
    # suggested, found by default or offered when adding
    add_column :suppliers, :active, :boolean, null: false, default: true
  end
end
