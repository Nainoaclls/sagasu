# The buyer records what each invited supplier answered (price, lead time, PDF quote) and
# awards the contract to one of them. Offers live next to the RFQ invitations of an approval.
class OffersController < ApplicationController
  include AiRateLimit

  before_action :set_approval
  limit_ai_requests only: :read # each reading may cost an AI call

  # A second submit (double click, another tab) updates the supplier's offer instead of hitting the unique index
  def create
    @offer = @approval.offers.find_or_initialize_by(supplier: snapshot_supplier(params.dig(:offer, :supplier_id)))
    authorize @offer
    @offer.assign_attributes(offer_params)
    save_and_respond
  end

  def update
    @offer = @approval.offers.find(params[:id])
    authorize @offer
    @offer.assign_attributes(offer_params)
    save_and_respond
  end

  # The buyer tells the suppliers how it ended, on this click: the award notice with the purchase order for each
  # awarded supplier, a thank-you for the ones who quoted and were not chosen. Each is told once.
  def announce
    authorize @approval.offers.build, :announce?
    result = OutcomeAnnouncement.new(@approval).send_all!(user: current_user)
    redirect_to approval_rfq_invitations_path(@approval), status: :see_other, **announce_flash(result)
  end

  # Every supplier's answer as a CSV (Excel), owner only: the offers hold prices
  def export
    authorize @approval.offers.build, :export?
    export = OffersExport.new(@approval, locale: I18n.locale)
    send_data export.render, filename: export.filename, type: "text/csv; charset=utf-8", disposition: "attachment"
  end

  # The buyer pastes the supplier's reply: Sagasu proposes price, currency, lead time and conditions in the
  # form (AI, or a plain reader without it). Nothing is saved: the buyer checks the fields, then saves.
  def read
    @offer = @approval.offers.find_or_initialize_by(supplier: snapshot_supplier(params[:supplier_id]))
    authorize @offer

    text = params[:reply].to_s.strip
    return respond_unread(t("offers.reading.empty")) if text.blank?

    reading = Ai::OfferReader.new(project: @approval.project, user: current_user, text: text).call
    prefill(@offer, reading)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: [offer_stream(reading: reading), reading_toast(reading)] }
      format.html { respond_unread(t("offers.reading.needs_javascript")) }
    end
  end

  # The buyer awards the contract for the groups this supplier covers: another supplier can take the other
  # groups, and an offer already awarded for the same groups is withdrawn (Offer#award!)
  def award
    @offer = @approval.offers.find(params[:id])
    authorize @offer
    if @offer.awardable?
      # Only a list of group positions means something (a partial award of an offer priced by group)
      groups = params[:groups] if params[:groups].is_a?(Array)
      @offer.award!(groups: groups)
      redirect_to approval_rfq_invitation_path(@approval, @offer.supplier),
                  notice: t("offers.flash.awarded", name: @offer.supplier.name), status: :see_other
    else
      redirect_to approval_rfq_invitation_path(@approval, @offer.supplier),
                  alert: t("offers.flash.needs_price"), status: :see_other
    end
  end

  # The buyer records when the awarded supplier delivered (or clears it): the supplier's on-time record
  def delivered
    @offer = @approval.offers.find(params[:id])
    authorize @offer
    if @offer.update(delivered_on: params.dig(:offer, :delivered_on).presence)
      redirect_to approval_rfq_invitations_path(@approval, anchor: "order-title"),
                  notice: t("deliveries.flash.saved", name: @offer.supplier.name), status: :see_other
    else
      redirect_to approval_rfq_invitations_path(@approval, anchor: "order-title"),
                  alert: @offer.errors.full_messages.to_sentence, status: :see_other
    end
  end

  # The buyer takes an award back (until the order is placed): the groups are open again
  def unaward
    @offer = @approval.offers.find(params[:id])
    authorize @offer
    @offer.unaward!
    redirect_to approval_rfq_invitation_path(@approval, @offer.supplier),
                notice: t("offers.flash.unawarded", name: @offer.supplier.name), status: :see_other
  end

  # The supplier's quote: only after the policy says so, then handed over by Active Storage
  def document
    @offer = @approval.offers.find(params[:id])
    authorize @offer
    return head :not_found unless @offer.document.attached?

    redirect_to rails_blob_path(@offer.document, disposition: "attachment"), status: :see_other
  end

  private

  def set_approval
    @approval = Approval.find(params[:approval_id])
  end

  def announce_flash(result)
    parts = [t("outcome_mails.flash.sent", count: result.sent)]
    parts << t("outcome_mails.flash.skipped", count: result.skipped) if result.skipped.positive?
    return { notice: parts.join(" ") } if result.failed.zero?

    { alert: [*parts, t("outcome_mails.flash.failed", count: result.failed)].join(" ") }
  end

  def offer_params
    params.require(:offer).permit(:price, :currency, :lead_time_days, :comment, :document, group_prices: {})
  end

  # Only suppliers on the frozen snapshot may receive an offer
  def snapshot_supplier(supplier_id)
    ids = @approval.snapshot_groups.flat_map { |group| Array(group["suppliers"]).map { |s| s["id"] } }
    Supplier.where(id: ids).find(supplier_id)
  end

  def save_and_respond
    if @offer.save
      respond_to do |format|
        format.turbo_stream { render turbo_stream: [offer_stream, saved_toast] }
        format.html do
          redirect_to approval_rfq_invitation_path(@approval, @offer.supplier),
                      notice: t("offers.flash.saved", name: @offer.supplier.name), status: :see_other
        end
      end
    else
      respond_to do |format|
        format.turbo_stream { render turbo_stream: offer_stream, status: :unprocessable_entity }
        format.html do
          redirect_to approval_rfq_invitation_path(@approval, @offer.supplier),
                      alert: @offer.errors.full_messages.to_sentence, status: :see_other
        end
      end
    end
  end

  # The form is replaced in place, so the confirmation has to come as a toast
  def saved_toast
    message = t("offers.flash.saved", name: @offer.supplier.name)
    turbo_stream.append("toasts", partial: "shared/toast", locals: { type: :notice, message: message })
  end

  def offer_stream(reading: nil)
    turbo_stream.replace("offer_section", partial: "offers/offer",
                                          locals: { approval: @approval, offer: @offer, supplier: @offer.supplier,
                                                    reading: reading })
  end

  # What was read goes into the form, never into the database; the buyer's own note is kept
  def prefill(offer, reading)
    offer.price = reading.price if reading.price
    offer.currency = reading.currency if reading.currency
    offer.lead_time_days = reading.lead_time_days if reading.lead_time_days
    return if reading.conditions.blank? || offer.comment.to_s.include?(reading.conditions)

    offer.comment = [offer.comment, reading.conditions].compact_blank.join("\n").first(1000)
  end

  def reading_toast(reading)
    key = reading.found? ? "offers.reading.found" : "offers.reading.nothing"
    turbo_stream.append("toasts", partial: "shared/toast",
                                  locals: { type: reading.found? ? :notice : :alert, message: t(key) })
  end

  def respond_unread(message)
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.append("toasts", partial: "shared/toast",
                                                           locals: { type: :alert, message: message })
      end
      format.html do
        redirect_to approval_rfq_invitation_path(@approval, @offer.supplier), alert: message, status: :see_other
      end
    end
  end
end
