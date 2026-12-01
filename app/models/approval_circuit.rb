# A circuit the buyer saved under their own name: who approves, in the order they were picked, and whether they
# decide at the same time or one after the other. Only a shortcut for the submission form: what is sent is still
# checked as always (the people must be approvers).
class ApprovalCircuit < ApplicationRecord
  belongs_to :user

  enum :circuit, { parallel: "parallel", sequential: "sequential" }, default: "parallel", validate: true

  normalizes :name, with: ->(name) { name.to_s.squish }

  validates :name, presence: true, length: { maximum: 60 }, uniqueness: { scope: :user_id, case_sensitive: false }
  validates :approver_ids, length: { minimum: 1, message: :none }

  # The people of the circuit in the order saved: whoever is no longer an approver (or an account) drops out
  def approvers
    ids = approver_ids
    User.approver.where(id: ids).sort_by { |user| ids.index(user.id) }
  end

  # Saves (or updates) the circuit the buyer just used under the name they gave
  def self.remember(user:, name:, approvers:, circuit:)
    saved = user.approval_circuits.where("lower(name) = ?", name.to_s.squish.downcase).first_or_initialize
    saved.name = name
    saved.update(approver_ids: approvers.map(&:id), circuit: circuit.presence_in(circuits.keys) || "parallel")
    saved
  end
end
