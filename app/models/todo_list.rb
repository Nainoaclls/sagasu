# What is waiting for the user on the home page, most urgent first and capped, so the dashboard says
# what to do before it shows numbers. A buyer sees their own projects that need a move (returned,
# approved with invitations still to send, drafts with their next step); an approver sees how many
# decisions are waiting (their queue is the approvals page).
class TodoList
  LIMIT = 5

  # kind: :returned, :decision_late, :certificates, :due_soon, :late, :invitations or :draft.
  # days: what is left before the answers are due (:due_soon).
  # step: ProjectNextAction::Step (drafts).
  # approval: the one that matters (the returned decision, the approved bidder list). sent/total: invitations
  # progress (total is also the number of late suppliers for :late, the days overdue for :decision_late).
  Item = Struct.new(:kind, :project, :step, :approval, :sent, :total, :days, keyword_init: true)

  # projects: the user's visible projects, newest activity first, with items, groups, suppliers and approvals loaded
  def initialize(user, projects)
    @user = user
    @projects = projects.select { |project| project.user_id == user.id }
  end

  def items
    @items ||= @user.buyer? ? all_items.first(LIMIT) : []
  end

  def approvals_waiting
    @user.pending_approvals_count
  end

  def empty?
    items.empty? && approvals_waiting.zero?
  end

  private

  def all_items
    returned_items + decision_items + certificate_items + invitation_items + draft_items
  end

  def returned_items
    @projects.select(&:returned?).map do |project|
      Item.new(kind: :returned, project: project, approval: project.latest_approval)
    end
  end

  # Submissions still waiting past the date the buyer wanted a decision by (total = days overdue)
  def decision_items
    @projects.select(&:pending_approval?).filter_map do |project|
      approval = project.latest_approval
      next unless approval&.decision_overdue?

      Item.new(kind: :decision_late, project: project, approval: approval, total: approval.overdue_days)
    end
  end

  # Open projects whose bidder list holds a supplier with a certificate expired or expiring (total = suppliers)
  def certificate_items
    @projects.reject(&:closed?).filter_map do |project|
      issues = project.certificate_issues
      Item.new(kind: :certificates, project: project, total: issues.size) if issues.any?
    end
  end

  # Approved bidder lists: first answers due soon with suppliers still silent, then the suppliers late in answering
  # (reminders), else those not all contacted yet
  def invitation_items
    # An order already placed asks nothing more of the buyer
    @projects.select { |project| project.approved? && !project.closed? }.filter_map do |project|
      approval = project.approvals.select(&:approved?).last
      invitation_item(project, approval) if approval
    end
  end

  def invitation_item(project, approval)
    tracking = RfqTracking.new(approval)
    silent = tracking.unanswered.size
    if tracking.due_soon? && silent.positive?
      return Item.new(kind: :due_soon, project: project, approval: approval, total: silent, days: tracking.days_left)
    end

    late = tracking.late_count
    return Item.new(kind: :late, project: project, approval: approval, total: late) if late.positive?

    total = approval.snapshot_supplier_count
    sent = approval.rfq_invitations.sent.count
    Item.new(kind: :invitations, project: project, approval: approval, sent: sent, total: total) if sent < total
  end

  def draft_items
    @projects.select(&:draft?).filter_map do |project|
      step = ProjectNextAction.for(project)
      Item.new(kind: :draft, project: project, step: step) if step
    end
  end
end
