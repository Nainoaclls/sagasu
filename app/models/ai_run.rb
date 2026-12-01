class AiRun < ApplicationRecord
  # A run still "running" after this long is considered lost (worker restarted): the UI stops waiting
  STALE_AFTER = 3.minutes

  belongs_to :project
  belongs_to :user
  belongs_to :item_group, optional: true
  has_many :group_suppliers, dependent: :nullify
  has_many :project_messages, dependent: :nullify # the bot's answers keep their text if the run goes

  # conversation: Sagasu answering a question asked with @sagasu in the project conversation
  # offer_reading: Sagasu reading a supplier's reply the buyer pasted, to prefill an offer
  # offer_analysis: Sagasu reading the offers received for a group side by side (prices: the owner only)
  enum :kind, { grouping: "grouping", supplier_suggestion: "supplier_suggestion", conversation: "conversation",
                offer_reading: "offer_reading", offer_analysis: "offer_analysis" }, validate: true
  # running: queued or in progress in a background job; succeeded: the model answered;
  # fallback: Sagasu's local matching was used instead; failed: nothing usable
  enum :status, { running: "running", succeeded: "succeeded", fallback: "fallback", failed: "failed" },
       default: "running", validate: true

  # Only for a regrouping: the proposed groups wait for the buyer (pending), who applies or dismisses them
  enum :proposal_state, { pending: "pending", applied: "applied", dismissed: "dismissed" }, prefix: :proposal

  scope :in_progress, -> { running.where(created_at: STALE_AFTER.ago..) }

  # The groups a grouping run proposed: [{ "title", "description", "reason", "item_ids" }]
  def proposed_groups
    Array(JSON.parse(output.to_s)["groups"])
  rescue JSON::ParserError
    []
  end

  # A proposal only makes sense for the materials it was made for
  def proposal_current?
    proposed_ids = proposed_groups.flat_map { |group| Array(group["item_ids"]) }.sort
    proposed_ids.present? && proposed_ids == project.items.pluck(:id).sort
  end
end
