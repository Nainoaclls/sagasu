# The owner asks for the offers received for a group to be read side by side (Ai::OfferAnalyzer: AI, or plain
# figures without it). The reading is kept as an AiRun and shown on the comparison page; it only observes.
class OfferAnalysesController < ApplicationController
  include AiRateLimit

  limit_ai_requests only: :create # each reading may cost an AI call

  def create
    item_group = ItemGroup.includes(:project).find(params[:item_group_id])
    authorize item_group, :analyse_offers?

    offers = SupplierComparison.new(item_group, user: current_user).columns.filter_map(&:offer)
    Ai::OfferAnalyzer.new(item_group: item_group, user: current_user, offers: offers, locale: I18n.locale).call
    back_to(item_group, notice: t("offer_analysis.flash.done"))
  rescue Ai::OfferAnalyzer::NotEnoughOffers
    back_to(item_group, alert: t("offer_analysis.flash.not_enough"))
  end

  private

  def back_to(item_group, **flash)
    redirect_to item_group_comparison_path(item_group, anchor: "offer-analysis"), status: :see_other, **flash
  end
end
