class ApprovalsController < ApplicationController
  # Story 13: the approver's queue — what they can decide now, what waits its turn, what is decided
  def index
    authorize Approval
    approvals = policy_scope(Approval).includes(project: %i[user items], steps: :approver).recent_first
    @pending, rest = approvals.partition do |approval|
      approval.steps.any? { |step| step.pending? && step.approver_id == current_user.id }
    end
    @waiting, @decided = rest.partition(&:pending?)
    # Most urgent first: the earliest date wanted, then the oldest request
    no_date = Date.new(9999, 12, 31)
    @pending = @pending.sort_by { |approval| [approval.decision_due_on || no_date, approval.created_at] }
  end

  # Story 12: the buyer sends the bidder list for approval, to one or several approvers
  def create
    @project = Project.find(params[:project_id])
    approvers, circuit = chosen_circuit
    authorize Approval.new(project: @project, approver: approvers.first)
    if approvers.empty?
      return redirect_to(@project, alert: t("flashes.approvals.choose_approver"),
                                   status: :see_other)
    end

    due_on = parse_date(params.dig(:approval, :decision_due_on))
    @project.submit_for_approval!(approvers: approvers, circuit: circuit,
                                  comment: params.dig(:approval, :buyer_comment), due_on: due_on)
    remember_circuit(approvers, circuit)
    redirect_to @project, notice: t("flashes.approvals.sent", name: approvers.map(&:name).to_sentence),
                          status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_to @project, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  # The buyer nudges the approvers whose decision is awaited: a notification each, once a day at most
  def remind
    @approval = Approval.find(params[:id])
    authorize @approval

    if @approval.remindable?
      @approval.remind!(by: current_user)
      redirect_to @approval.project, notice: t("decision_deadline.flash.reminded", names: @approval.waiting_for_names),
                                     status: :see_other
    else
      redirect_to @approval.project, alert: t("decision_deadline.flash.too_soon"), status: :see_other
    end
  end

  # The approval form as a PDF, generated on demand from the frozen snapshot (no AI involved)
  def document
    @approval = Approval.find(params[:id])
    authorize @approval

    document = ApprovalDocument.new(@approval, locale: I18n.locale)
    send_data document.render, filename: document.filename,
                               type: "application/pdf", disposition: "inline"
  end

  # The approver whose turn it is hands their decision to a colleague (see Approval#delegate_step!)
  def delegate
    @approval = Approval.find(params[:id])
    authorize @approval

    colleague = User.approver.find_by(id: params[:delegate_to])
    @approval.delegate_step!(from: current_user, to: colleague)
    # The project is no longer the delegator's to open: back to their queue
    redirect_to approvals_path, notice: t("decision_deadline.flash.delegated", name: colleague.name), status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_to @approval.project, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  # The buyer takes a pending submission back to keep editing it
  def withdraw
    @approval = Approval.find(params[:id])
    authorize @approval

    if @approval.withdraw!
      redirect_to @approval.project, notice: t("flashes.approvals.withdrawn"), status: :see_other
    else
      redirect_to @approval.project, alert: t("flashes.approvals.cannot_withdraw"), status: :see_other
    end
  end

  # Purchase order (PDF) of an awarded offer, owner only, generated on the fly (no AI). One order per
  # supplier: ?offer_id= picks it, the first award by default.
  def purchase_order
    @approval = Approval.find(params[:id])
    awarded = @approval.offers.where(awarded: true).order(:awarded_at, :id)
    @offer = (params[:offer_id].present? ? awarded.find_by(id: params[:offer_id]) : awarded.first) ||
             @approval.offers.build
    authorize @offer, :purchase_order?

    document = PurchaseOrderDocument.new(@offer, locale: I18n.locale)
    send_data document.render, filename: document.filename,
                               type: "application/pdf", disposition: "inline"
  end

  # The decision date (and, for the buyer, the supplier answer date) as a calendar file
  def calendar
    @approval = Approval.find(params[:id])
    authorize @approval, :calendar?

    file = CalendarFile.new(@approval, user: current_user, link: project_url(@approval.project), locale: I18n.locale)
    return redirect_to(@approval.project, alert: t("calendar.none"), status: :see_other) if file.events.empty?

    send_data file.render, filename: file.filename, type: "text/calendar; charset=utf-8", disposition: "attachment"
  end

  # Story 14: approve, or return with a comment
  def update
    @approval = Approval.find(params[:id])
    authorize @approval

    decision = params.dig(:approval, :status).to_s
    unless %w[approved returned].include?(decision)
      return redirect_to(@approval.project, alert: t("flashes.approvals.choose_decision"), status: :see_other)
    end

    @approval.decide_step!(approver: current_user, decision: decision, comment: params.dig(:approval, :comment))
    redirect_to approvals_path, notice: decision_notice(decision), status: :see_other
  rescue ActiveRecord::RecordInvalid => e
    redirect_to @approval.project, alert: e.record.errors.full_messages.to_sentence, status: :see_other
  end

  private

  # The approvers of the submission and whether they decide together or in turn. Sequential circuits decide in the
  # order the buyer picked: keep it (where(id:) loses it). Nobody picked: a saved circuit chosen stands in, with its
  # own mode (what the form fills in with JavaScript).
  def chosen_circuit
    ids = Array(params.dig(:approval, :approver_ids)).compact_blank.map(&:to_s)
    circuit = params.dig(:approval, :circuit).presence
    if ids.empty? && (saved = saved_circuit)
      ids = saved.approvers.map { |user| user.id.to_s }
      circuit = saved.circuit
    end
    [User.approver.where(id: ids).sort_by { |user| ids.index(user.id.to_s) || ids.size }, circuit]
  end

  # A circuit the buyer saved earlier and chose in the form (theirs only)
  def saved_circuit
    id = params.dig(:approval, :saved_circuit_id)
    current_user.approval_circuits.find_by(id: id) if id.present?
  end

  # "Save this circuit as…": under the name given, replacing a circuit of the same name
  def remember_circuit(approvers, circuit)
    name = params.dig(:approval, :save_circuit_as).to_s.squish
    return if name.blank?

    ApprovalCircuit.remember(user: current_user, name: name, approvers: approvers, circuit: circuit.to_s)
  end

  # An empty or unreadable date means "no date wanted"
  def parse_date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue ArgumentError
    nil
  end

  # The approver's own step is approved/returned; in a circuit the whole approval may still wait for others.
  def decision_notice(decision)
    unless decision == "approved"
      return t("flashes.approvals.returned", title: @approval.project.title, buyer: @approval.project.user.name)
    end
    return t("flashes.approvals.approved", title: @approval.project.title) if @approval.approved?

    t("approval_circuit.flash.step_approved")
  end
end
