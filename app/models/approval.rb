class Approval < ApplicationRecord
  belongs_to :project
  # The first approver of the circuit, kept for the single-approver displays; the steps carry the circuit.
  belongs_to :approver, class_name: "User", inverse_of: :approvals_to_decide
  has_many :steps, -> { in_order }, class_name: "ApprovalStep", dependent: :destroy, inverse_of: :approval
  has_many :approvers, through: :steps
  has_many :rfq_invitations, dependent: :destroy
  has_many :offers, dependent: :destroy
  has_many :supplier_questions, dependent: :destroy

  # withdrawn: the buyer took the submission back before the approver decided
  enum :status, { pending: "pending", approved: "approved", returned: "returned", withdrawn: "withdrawn" },
       default: "pending", validate: true
  enum :circuit, { parallel: "parallel", sequential: "sequential" }, default: "parallel", validate: true

  validates :comment, length: { maximum: 1000 }
  validates :comment, presence: { message: :required_to_return }, if: :returned?
  validate :approver_has_approver_role
  validate :single_pending_approval, on: :create
  validate :decision_due_on_not_past, on: :create

  scope :recent_first, -> { order(created_at: :desc) }

  # The buyer may nudge the approvers who can act now, but not more than once a day
  REMINDER_INTERVAL = 1.day

  # Past the date the buyer asked a decision by (nothing is late without a date)
  def decision_overdue?
    pending? && decision_due_on.present? && Date.current > decision_due_on
  end

  def overdue_days
    (Date.current - decision_due_on).to_i if decision_overdue?
  end

  def remindable?
    pending? && (reminded_at.nil? || reminded_at < REMINDER_INTERVAL.ago)
  end

  # A "reminder" notification to each approver whose step is pending (the others are not waited for yet)
  def remind!(by:)
    with_lock do
      actionable_steps.each do |step|
        Notification.notify!(user: step.approver, project: project, kind: :reminder, actor: by)
      end
      update!(reminded_at: Time.current)
    end
  end

  # Story 14 (single-approver shortcut): decide the step of the approval's first approver.
  def decide!(decision:, comment: nil)
    decide_step!(approver: approver, decision: decision, comment: comment)
  end

  # An approver decides their own step. A return ends the whole approval; the project follows.
  def decide_step!(approver:, decision:, comment: nil)
    # Row lock: two approvers deciding at the same moment each see the other's step, so the last one
    # to decide always closes the approval (without it both could see a pending step and none would)
    with_lock do
      step = steps.find_by!(approver: approver)
      raise(ActiveRecord::RecordInvalid, step.tap { _1.errors.add(:base, :not_your_turn) }) unless step.pending?

      step.update!(status: decision, comment: comment, decided_at: Time.current)
      if step.returned?
        steps.where(status: %w[pending waiting]).update_all(status: "skipped", updated_at: Time.current)
        update!(status: :returned, comment: comment, decided_at: Time.current)
        project.update!(status: :returned)
        Notification.notify!(user: project.user, project: project, kind: :returned, actor: approver)
      elsif steps.where.not(status: :approved).none?
        update!(status: :approved, decided_at: Time.current)
        project.update!(status: :approved)
        Notification.notify!(user: project.user, project: project, kind: :approved, actor: approver)
      elsif sequential?
        hand_to_next_approver
      end
    end
  end

  # The colleagues an approver could hand a decision to: approvers who are not in the circuit yet
  def delegation_candidates
    User.approver.where.not(id: steps.map(&:approver_id)).order(:name)
  end

  # An approver whose turn it is hands their decision over to a colleague who is not in the circuit yet.
  # The step stays where it is (same position, still pending); the colleague must decide, the buyer is told,
  # and the circuit keeps who it came from. A decision is handed over once: the colleague decides.
  # Raises RecordInvalid when the colleague cannot take it.
  def delegate_step!(from:, to:)
    with_lock { hand_over!(steps.find_by!(approver: from, status: :pending), from: from, to: to) }
  end

  # A step that has just become the turn of an approver who is away goes to their stand-in, the same way as a
  # delegation (once; the circuit keeps who it came from). False, and the step stays, when nobody can take it
  # (no stand-in, the stand-in away too or already in the circuit). The caller holds the lock or just created it.
  def hand_over_if_away!(step)
    stand_in = step.approver.acting_stand_in
    return false unless stand_in && step.pending?

    hand_over!(step, from: step.approver, to: stand_in)
    true
  rescue ActiveRecord::RecordInvalid
    false
  end

  # The buyer takes the submission back while it is still pending: the project is a draft again and the
  # approvers no longer see it. False when every approver already decided in the meantime.
  def withdraw!
    with_lock do
      return false unless pending?

      steps.where(status: %w[pending waiting]).update_all(status: "skipped", updated_at: Time.current)
      update!(status: :withdrawn, decided_at: Time.current)
      project.update!(status: :draft)
      approvers.each do |approver|
        Notification.notify!(user: approver, project: project, kind: :withdrawn, actor: project.user)
      end
      true
    end
  end

  def submitted_at
    Time.zone.parse(snapshot["submitted_at"].to_s) || created_at
  end

  def snapshot_groups
    Array(snapshot["groups"])
  end

  # The documents that went with the request: [{ "blob_id", "filename", "byte_size", "content_type" }]
  def snapshot_documents
    Array(snapshot["documents"])
  end

  # The positions of the snapshot groups where a supplier is on the bidder list: what an order with them covers
  # (the snapshot is frozen, so a position is a stable name for a group)
  def group_indexes_for(supplier_id)
    snapshot_groups.each_index.select do |index|
      Array(snapshot_groups[index]["suppliers"]).any? { |entry| entry["id"] == supplier_id }
    end
  end

  # Groups no awarded offer covers yet
  def uncovered_group_indexes
    covered = offers.where(awarded: true).flat_map(&:awarded_scope)
    snapshot_groups.each_index.to_a - covered
  end

  def snapshot_supplier_count
    snapshot_groups.sum { |group| Array(group["suppliers"]).size }
  end

  # The steps someone can decide right now (all of them in parallel, one at a time in sequence)
  def actionable_steps
    steps.select(&:pending?)
  end

  # For the screens that name "the approver": who decided the approval (the one who returned it, else the
  # last to approve), who it waits for, and everyone in the circuit. The first approver is only a fallback.
  def deciding_approver
    step = steps.detect(&:returned?) || steps.select(&:approved?).max_by(&:decided_at)
    step&.approver || approver
  end

  def waiting_for_names
    names = actionable_steps.map { |step| step.approver.name }
    (names.presence || [approver.name]).to_sentence
  end

  def approver_names
    (steps.map { |step| step.approver.name }.presence || [approver.name]).to_sentence
  end

  private

  # Sequential circuit: the approver who just approved hands over to the next in line.
  def hand_to_next_approver
    nxt = steps.detect(&:waiting?)
    return unless nxt

    nxt.update!(status: :pending)
    return if hand_over_if_away!(nxt)

    Notification.notify!(user: nxt.approver, project: project, kind: :submitted, actor: project.user)
  end

  def hand_over!(step, from:, to:)
    unless step.delegated_from_id.nil? && to&.approver? && steps.none? { |other| other.approver_id == to.id }
      step.errors.add(:base, :cannot_delegate)
      raise ActiveRecord::RecordInvalid, step
    end

    step.update!(approver: to, delegated_from: from, delegated_at: Time.current)
    update!(approver: to) if step.position.zero? # the "first approver" pointer follows the first step
    Notification.notify!(user: to, project: project, kind: :submitted, actor: project.user)
    Notification.notify!(user: project.user, project: project, kind: :delegated, actor: from)
  end

  def approver_has_approver_role
    errors.add(:approver, :approver_role) unless approver&.approver?
  end

  def decision_due_on_not_past
    errors.add(:decision_due_on, :past) if decision_due_on && decision_due_on < Date.current
  end

  def single_pending_approval
    return unless project && project.approvals.pending.where.not(id: id).exists?

    errors.add(:base, :already_pending)
  end
end
