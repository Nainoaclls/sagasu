class AddBotToProjectMessages < ActiveRecord::Migration[8.1]
  def change
    # Sagasu's own answers in the conversation: no author, and the AI run that produced them
    change_column_null :project_messages, :user_id, true
    add_column :project_messages, :bot, :boolean, null: false, default: false
    add_reference :project_messages, :ai_run, foreign_key: { on_delete: :nullify }
  end
end
