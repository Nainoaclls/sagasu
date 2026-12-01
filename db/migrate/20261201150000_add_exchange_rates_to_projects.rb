# Rates the buyer types in for a project: how much of the budget currency one unit of another currency is worth
# ({ "USD" => "150" } with a budget in yen: 1 USD = 150 yen). Sagasu never guesses a rate: without one, amounts in
# another currency are simply not compared with the budget.
class AddExchangeRatesToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :exchange_rates, :jsonb, null: false, default: {}
  end
end