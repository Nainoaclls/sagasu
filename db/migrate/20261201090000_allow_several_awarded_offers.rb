# A contract can now be split between suppliers: one awarded offer per bidder-list group instead of one per
# approval. Which offers may be awarded together depends on the frozen snapshot (Offer#award! checks it under
# the approval's lock), so the old "one awarded offer per approval" index goes.
class AllowSeveralAwardedOffers < ActiveRecord::Migration[8.1]
  def up
    remove_index :offers, name: "index_offers_on_awarded_approval"
  end

  def down
    add_index :offers, :approval_id, unique: true, where: "awarded", name: "index_offers_on_awarded_approval"
  end
end
