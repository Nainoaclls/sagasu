class AddAwardedAtToOffers < ActiveRecord::Migration[8.1]
  def change
    add_column :offers, :awarded_at, :datetime
  end
end
