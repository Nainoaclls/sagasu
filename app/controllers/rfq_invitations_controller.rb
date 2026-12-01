# After approval, the buyer contacts each selected supplier from the frozen snapshot.
# The text is rebuilt on the fly (RfqInvitationBuilder); only what the buyer did is stored (sent, reminded,
# declined) and the date suppliers are asked to answer by. Where each supplier stands is RfqTracking.
# Nothing is emailed on its own: the buyer uses the mailto link, copies the text, or clicks "Send from Sagasu"
# (#deliver, only where SMTP is configured).
class RfqInvitationsController < ApplicationController
  # What a failed delivery can raise (a refused connection, a timeout, the server saying no)
  MAIL_ERRORS = [Net::SMTPError, Net::OpenTimeout, Net::ReadTimeout, Errno::ECONNREFUSED, SocketError].freeze

  before_action :set_approval

  def index
    authorize @approval, policy_class: RfqInvitationPolicy
    policy_scope(RfqInvitation).where(approval: @approval).load
    @offers_by_supplier = @approval.offers.index_by(&:supplier_id)
    @tracking = RfqTracking.new(@approval)
  end

  def show
    load_supplier_and_invitation
    authorize @invitation, policy_class: RfqInvitationPolicy
    # The supplier's private reply link needs the invitation row (it holds the token); the unique index
    # makes two tabs opening the page at once end up with the same row
    @invitation = @approval.rfq_invitations.create_or_find_by!(supplier: @supplier) if @invitation.new_record?
    @reply_url = supplier_reply_url(@invitation.reply_token!)
    # The text is written in the supplier's language unless the buyer picks another one
    @language = params[:lang].presence_in(RfqInvitationBuilder::LANGUAGES) ||
                RfqInvitationBuilder.default_language(@supplier)
    @builder = RfqInvitationBuilder.new(approval: @approval, supplier: @supplier, locale: @language,
                                        reply_url: @reply_url)
    @offer = @approval.offers.find_or_initialize_by(supplier: @supplier)
    @state = RfqTracking.new(@approval).rows.find { |row| row.supplier.id == @supplier.id }&.state
  end

  # The buyer confirms they contacted the supplier (by email, phone, …)
  def mark_sent
    load_supplier_and_invitation
    authorize @invitation, policy_class: RfqInvitationPolicy

    @invitation.save! if @invitation.new_record?
    @invitation.mark_sent!(by: current_user)
    redirect_to approval_rfq_invitations_path(@approval),
                notice: t("rfq_invitations.flash.sent", name: @supplier.name), status: :see_other
  end

  # The buyer sends the invitation (or a reminder, kind=reminder) from Sagasu: the same text as the copy and
  # mail buttons, with the reply link, replies going to the buyer. Only on that click, never automatically.
  def deliver
    load_supplier_and_invitation
    authorize @invitation, :deliver?, policy_class: RfqInvitationPolicy
    @invitation = @approval.rfq_invitations.create_or_find_by!(supplier: @supplier) if @invitation.new_record?

    reminder = params[:kind] == "reminder"
    return deliver_refused(reminder) unless deliverable?(reminder)

    send_mail(reminder)
    reminder ? @invitation.remind!(by: current_user) : @invitation.mark_sent!(by: current_user)
    redirect_to approval_rfq_invitation_path(@approval, @supplier, lang: params[:lang]),
                notice: t("rfq_mail.flash.sent", name: @supplier.name, email: @supplier.email), status: :see_other
  rescue *MAIL_ERRORS => e
    Rails.logger.warn("RFQ e-mail to supplier ##{@supplier&.id} failed: #{e.class}")
    redirect_to approval_rfq_invitation_path(@approval, @supplier, lang: params[:lang]),
                alert: t("rfq_mail.flash.failed"), status: :see_other
  end

  # The date by which suppliers are asked to answer (empty = none); not in the past
  def due
    authorize @approval, :due?, policy_class: RfqInvitationPolicy
    date = parse_date(params[:rfq_due_on])
    if params[:rfq_due_on].present? && (date.nil? || date < Date.current)
      return redirect_to(approval_rfq_invitations_path(@approval), alert: t("reply_tracking.flash.bad_date"),
                                                                   status: :see_other)
    end

    @approval.update!(rfq_due_on: date)
    redirect_to approval_rfq_invitations_path(@approval),
                notice: t(date ? "reply_tracking.flash.due_set" : "reply_tracking.flash.due_cleared",
                          date: (l(date, format: :long) if date)), status: :see_other
  end

  # The supplier said no: out of the "waiting" list; reopen takes it back
  def decline
    update_invitation(:decline?, "reply_tracking.flash.declined") { |invitation| invitation.decline!(by: current_user) }
  end

  def reopen
    update_invitation(:reopen?, "reply_tracking.flash.reopened", &:reopen!)
  end

  # A reminder went out (the buyer sent it from their own mailbox)
  def remind
    update_invitation(:remind?, "reply_tracking.flash.reminded", to: :show) do |invitation|
      invitation.remind!(by: current_user)
    end
  end

  private

  # An invitation is sent once; a reminder only to a supplier who was contacted and has neither answered nor declined
  def deliverable?(reminder)
    return !@invitation.sent? unless reminder

    %i[waiting late].include?(RfqTracking.new(@approval).rows.find { |row| row.supplier.id == @supplier.id }&.state)
  end

  def deliver_refused(reminder)
    redirect_to approval_rfq_invitation_path(@approval, @supplier, lang: params[:lang]),
                alert: t(reminder ? "rfq_mail.flash.no_reminder" : "rfq_mail.flash.already_sent"), status: :see_other
  end

  def send_mail(reminder)
    language = params[:lang].presence_in(RfqInvitationBuilder::LANGUAGES) ||
               RfqInvitationBuilder.default_language(@supplier)
    mailer = RfqInvitationMailer.with(invitation: @invitation, user: current_user, language: language,
                                      reply_url: supplier_reply_url(@invitation.reply_token!))
    (reminder ? mailer.reminder : mailer.invitation).deliver_now
  end

  def set_approval
    @approval = Approval.find(params[:approval_id])
  end

  def update_invitation(query, notice_key, to: :index)
    load_supplier_and_invitation
    authorize @invitation, query, policy_class: RfqInvitationPolicy

    @invitation.save! if @invitation.new_record?
    yield @invitation
    target = to == :show ? approval_rfq_invitation_path(@approval, @supplier) : approval_rfq_invitations_path(@approval)
    redirect_to target, notice: t(notice_key, name: @supplier.name), status: :see_other
  end

  def parse_date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue ArgumentError
    nil
  end

  # Suppliers on the frozen snapshot, in group order
  def snapshot_suppliers
    ids = @approval.snapshot_groups.flat_map { |group| Array(group["suppliers"]).map { |s| s["id"] } }.uniq
    Supplier.where(id: ids).sort_by { |supplier| ids.index(supplier.id) }
  end

  def invitation_for(supplier)
    @approval.rfq_invitations.find_or_initialize_by(supplier: supplier)
  end

  def load_supplier_and_invitation
    @supplier = snapshot_suppliers.find { |supplier| supplier.id == params[:id].to_i }
    raise ActiveRecord::RecordNotFound unless @supplier

    @invitation = invitation_for(@supplier)
  end
end
