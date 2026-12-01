# When the supplier first opened their reply link: tells the buyer "read, not answered yet" from "never opened".
class AddOpenedAtToRfqInvitations < ActiveRecord::Migration[8.1]
  def change
    add_column :rfq_invitations, :opened_at, :datetime
  end
end
