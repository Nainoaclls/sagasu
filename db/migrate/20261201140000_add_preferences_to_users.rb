# What a person chooses for themselves: the language they read Sagasu in (kept on any device, and used for the
# e-mails they get) and whether the notifications are also e-mailed to them.
class AddPreferencesToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :locale, :string
    add_column :users, :email_notifications, :boolean, null: false, default: true
  end
end
