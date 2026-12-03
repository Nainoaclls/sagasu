# When the awarded supplier actually delivered: compared with the lead time it announced, for its track record
class AddDeliveredOnToOffers < ActiveRecord::Migration[8.1]
  def change
    add_column :offers, :delivered_on, :date
  end
end
