# An offer can price each group of the bidder list on its own, so the buyer can award only some of them.
# group_prices: { "<position of the group in the frozen snapshot>" => "amount" }, all groups or none.
# awarded_indexes: the groups an award covers; empty means every group the supplier was asked about
# (what an award always meant before), so existing awards keep their meaning.
class AddGroupPricesToOffers < ActiveRecord::Migration[8.1]
  def change
    add_column :offers, :group_prices, :jsonb, null: false, default: {}
    add_column :offers, :awarded_indexes, :integer, array: true, null: false, default: []
  end
end
