# The supplier answers from a private link (no account): the invitation carries an unguessable token, and an
# offer remembers whether the buyer typed it or the supplier sent it.
class AddSupplierReplyLink < ActiveRecord::Migration[8.1]
  def change
    add_column :rfq_invitations, :reply_token, :string
    add_index :rfq_invitations, :reply_token, unique: true

    add_column :offers, :source, :string, null: false, default: "buyer"
    add_column :offers, :submitted_at, :datetime
  end
end
