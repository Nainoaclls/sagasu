# A supplier's certificates with their dates (idea taken from Gon's version): ISO 9001, JIS marks, CE…, who issued
# them and until when they are valid, so a buyer sees what has expired or is about to.
class CreateHomologations < ActiveRecord::Migration[8.1]
  def change
    create_table :homologations do |t|
      t.references :supplier, null: false, foreign_key: true
      t.references :user, foreign_key: true # who recorded it
      t.string :certificate, null: false
      t.string :issuer
      t.string :number
      t.text :scope
      t.date :issued_on
      t.date :expires_on
      t.timestamps
    end
    add_index :homologations, :expires_on
    add_check_constraint :homologations, "expires_on IS NULL OR issued_on IS NULL OR expires_on >= issued_on",
                         name: "homologations_dates_in_order"
  end
end
