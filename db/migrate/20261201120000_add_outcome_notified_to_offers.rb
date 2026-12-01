# Which suppliers were told the outcome (the award with its purchase order, or a thank-you when another
# supplier was chosen), so that a second click only reaches the ones who were not told yet.
class AddOutcomeNotifiedToOffers < ActiveRecord::Migration[8.1]
  def change
    add_column :offers, :award_notified_at, :datetime
    add_column :offers, :regret_notified_at, :datetime
  end
end
