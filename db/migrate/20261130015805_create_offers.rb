class CreateOffers < ActiveRecord::Migration[8.1]
  def change
    create_table :offers do |t|
      t.references :approval, null: false, foreign_key: true
      t.references :supplier, null: false, foreign_key: true
      t.decimal :price, precision: 14, scale: 2
      t.string :currency
      t.integer :lead_time_days
      t.text :comment
      t.boolean :awarded, null: false, default: false

      t.timestamps
    end
    add_index :offers, [:approval_id, :supplier_id], unique: true
    # Only one supplier can win the contract for an approval.
    add_index :offers, :approval_id, unique: true, where: "awarded", name: "index_offers_on_awarded_approval"
  end
end
