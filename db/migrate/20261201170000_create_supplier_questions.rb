# A supplier asks the buyer something from their reply page ("does the price include delivery?"). The buyer answers
# once, and can share the answer (without the question's author) with every supplier invited, so that the offers
# stay comparable.
class CreateSupplierQuestions < ActiveRecord::Migration[8.1]
  def change
    create_table :supplier_questions do |t|
      t.references :approval, null: false, foreign_key: true
      t.references :supplier, null: false, foreign_key: true
      t.text :body, null: false
      t.text :answer
      t.boolean :shared, null: false, default: true
      t.datetime :answered_at
      t.references :answered_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :supplier_questions, %i[approval_id supplier_id]
  end
end