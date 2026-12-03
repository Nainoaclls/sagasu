# An approver away until a date, and the colleague who takes their decisions meanwhile
class AddAbsenceToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :away_until, :date
    add_reference :users, :stand_in, foreign_key: { to_table: :users, on_delete: :nullify }, null: true
  end
end
