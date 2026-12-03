# A buyer records a supplier's certificate, or removes one, from the supplier page. Turbo Stream refreshes the
# certificates card (refresh.turbo_stream.erb); without JavaScript the page is reloaded.
class HomologationsController < ApplicationController
  def create
    @supplier = Supplier.find(params[:supplier_id])
    @homologation = @supplier.homologations.new(homologation_params.merge(user: current_user))
    authorize @homologation

    if @homologation.save
      respond(notice: t("homologations.flash.added", certificate: @homologation.certificate))
    else
      @draft = @homologation
      respond(alert: @homologation.errors.full_messages.to_sentence, status: :unprocessable_entity)
    end
  end

  def destroy
    @homologation = Homologation.find(params[:id])
    @supplier = @homologation.supplier
    authorize @homologation
    @homologation.destroy!
    respond(notice: t("homologations.flash.removed", certificate: @homologation.certificate))
  end

  private

  def respond(status: :ok, **message)
    respond_to do |format|
      format.turbo_stream do
        message.each { |type, text| flash.now[type] = text }
        render :refresh, status: status
      end
      format.html { redirect_to supplier_path(@supplier, anchor: "homologations"), **message, status: :see_other }
    end
  end

  def homologation_params
    params.require(:homologation).permit(:certificate, :issuer, :number, :scope, :issued_on, :expires_on)
  end
end
