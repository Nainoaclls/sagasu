# Suppliers of the made-up demo set (see DemoWorld) are marked, so screens say so and they can be removed in one go.
class AddDemoToSuppliers < ActiveRecord::Migration[8.1]
  def change
    add_column :suppliers, :demo, :boolean, default: false, null: false
  end
end
