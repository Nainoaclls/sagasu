# The buyer records what each invited supplier answered (price, lead time, PDF quote) and
# awards the contract to one of them. Offers live next to the RFQ invitations of an approval.
class OffersController < ApplicationController
  before_action :set_approval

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

  # The buyer awards the contract: one awarded offer per approval (Offer#award! is exclusive)
  def award
    @offer = @approval.offers.find(params[:id])
    authorize @offer
    if @offer.awardable?
      @offer.award!
      redirect_to approval_rfq_invitation_path(@approval, @offer.supplier),
                  notice: t("offers.flash.awarded", name: @offer.supplier.name), status: :see_other
    else
      redirect_to approval_rfq_invitation_path(@approval, @offer.supplier),
                  alert: t("offers.flash.needs_price"), status: :see_other
    end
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

  def offer_params
    params.require(:offer).permit(:price, :currency, :lead_time_days, :comment, :document)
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

  def offer_stream
    turbo_stream.replace("offer_section", partial: "offers/offer",
                                          locals: { approval: @approval, offer: @offer, supplier: @offer.supplier })
  end
end
