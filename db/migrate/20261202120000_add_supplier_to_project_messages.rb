# A conversation message can be about one supplier of the project (idea taken from Gon's version): it shows on that
# supplier's card in the bidder list, and in the Conversation like any message. Messages are never edited.
class AddSupplierToProjectMessages < ActiveRecord::Migration[8.1]
  def change
    add_reference :project_messages, :supplier, foreign_key: true, null: true
  end
end
