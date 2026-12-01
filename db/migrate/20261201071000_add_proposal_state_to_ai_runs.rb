class AddProposalStateToAiRuns < ActiveRecord::Migration[8.1]
  def change
    # A regrouping proposes before it replaces: nil = the run applied its result by itself,
    # otherwise pending / applied / dismissed (the buyer decides)
    add_column :ai_runs, :proposal_state, :string
    add_index :ai_runs, [:project_id, :proposal_state], where: "proposal_state IS NOT NULL",
                                                        name: "index_ai_runs_on_project_and_proposal_state"
  end
end
