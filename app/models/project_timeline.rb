# Everything that happened on one project, oldest first (the conversation page): creation, AI runs,
# submissions and decisions, and the messages people exchanged in between. Traceability: AI runs show
# what ran and how it ended, never the prompt or output, which may carry review content.
class ProjectTimeline
  # message: the ProjectMessage itself (kind :message), rendered by its own partial so a live one looks the same
  Event = Struct.new(:kind, :at, :actor_name, :group_title, :ai_status, :model, :approver_name, :comment,
                     :supplier_name, :message, keyword_init: true)

  def initialize(project)
    @project = project
  end

  def events
    (creation_events + ai_events + approval_events + invitation_events + award_events + order_events +
      message_events).sort_by(&:at)
  end

  private

  def creation_events
    [Event.new(kind: :created, at: @project.created_at, actor_name: @project.user.name)]
  end

  def ai_events
    # Conversation runs are left out (Sagasu's answer is in the feed itself), and so are readings of a
    # supplier's reply: they only prefill a form the buyer checks, and the reply may carry prices
    @project.ai_runs.where.not(kind: %w[conversation offer_reading offer_analysis]).includes(:user,
                                                                                             :item_group).map do |run|
      Event.new(kind: run.grouping? ? :grouping : :suggestion, at: run.created_at, actor_name: run.user.name,
                group_title: run.item_group&.title, ai_status: run.status, model: run.model)
    end
  end

  def approval_events
    @project.approvals.includes(:approver, steps: %i[approver delegated_from]).flat_map do |approval|
      [submitted_event(approval), *delegation_events(approval), *step_events(approval),
       decision_event(approval)].compact
    end
  end

  # Sent to the approvers the buyer chose: a step handed over since still names who it was sent to
  def submitted_event(approval)
    originals = approval.steps.map { |step| (step.delegated_from || step.approver).name }
    Event.new(kind: :submitted, at: approval.created_at, actor_name: @project.user.name,
              approver_name: originals.to_sentence, comment: approval.snapshot["buyer_comment"].presence)
  end

  # An approver handed their decision to a colleague
  def delegation_events(approval)
    approval.steps.select(&:delegated_at?).map do |step|
      Event.new(kind: :delegated, at: step.delegated_at, actor_name: step.delegated_from.name,
                approver_name: step.approver.name)
    end
  end

  # Each decided step of the circuit, so a parallel or sequential approval shows who decided when.
  def step_events(approval)
    approval.steps.select { |step| step.approved? && step.decided_at? }.map do |step|
      Event.new(kind: :step_approved, at: step.decided_at, actor_name: step.approver.name)
    end
  end

  def decision_event(approval)
    return unless approval.decided_at?

    # A withdrawal is the buyer's act; in a circuit the decision belongs to the approver who took it
    actor = approval.withdrawn? ? @project.user.name : deciding_approver_name(approval)
    Event.new(kind: approval.status.to_sym, at: approval.decided_at, actor_name: actor,
              comment: approval.comment.presence)
  end

  def deciding_approver_name(approval)
    decided = approval.steps.select(&:decided_at?)
    step = approval.returned? ? decided.detect(&:returned?) : decided.max_by(&:decided_at)
    step&.approver&.name || approval.approver.name
  end

  # RFQ invitations the buyer marked as sent (RfqInvitation carries no text, just the act)
  def invitation_events
    RfqInvitation.sent.includes(:supplier, :user)
                 .where(approval: @project.approvals).map do |invitation|
      Event.new(kind: :invited, at: invitation.sent_at, actor_name: invitation.user&.name,
                supplier_name: invitation.supplier.name)
    end
  end

  # The awarded offer is the buyer's decision, so the buyer is the actor
  def award_events
    Offer.where(awarded: true, approval: @project.approvals).includes(:supplier).map do |offer|
      Event.new(kind: :awarded, at: offer.awarded_at || offer.updated_at,
                actor_name: @project.user.name, supplier_name: offer.supplier.name)
    end
  end

  # The buyer placed the order with the awarded supplier (or suppliers)
  def order_events
    return [] unless @project.closed?

    [Event.new(kind: :ordered, at: @project.closed_at, actor_name: @project.user.name,
               supplier_name: @project.awarded_offers.map { |offer| offer.supplier.name }.to_sentence)]
  end

  def message_events
    @project.project_messages.includes(:user).map do |message|
      Event.new(kind: :message, at: message.created_at, actor_name: message.author_name, message: message)
    end
  end
end
