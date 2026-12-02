# Reviews can rate a supplier criterion by criterion (quality, delivery, communication, price), and the made-up
# reviews of the demo set (see DemoWorld) are marked so screens say so and the AI never reads them.
class AddCriteriaAndDemoToReviews < ActiveRecord::Migration[8.1]
  def change
    add_column :reviews, :criteria, :jsonb, default: {}, null: false
    add_column :reviews, :demo, :boolean, default: false, null: false
  end
end
