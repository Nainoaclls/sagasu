# The page a supplier opens from the link in the RFQ invitation: they see the materials asked for, send their
# price, lead time and PDF quote (or decline), and can correct their answer until the contract is awarded.
#
# No account and no Pundit policy: there is no user, and the unguessable token in the address grants this one
# invitation and nothing else. The page shows only the frozen material list, never the budget, the other
# suppliers or other offers. The buyer is notified and the offer lands in the usual comparison.
class SupplierRepliesController < ApplicationController
  skip_before_action :authenticate_user!
  skip_after_action :verify_authorized, :verify_policy_scoped, raise: false

  rate_limit to: 20, within: 5.minutes, only: %i[update decline ask],
             with: -> { render :limited, status: :too_many_requests }

  layout "supplier_reply"
  before_action :private_page

  def show
    # A signed-in person looking (the buyer previewing the page, a colleague) is not the supplier opening it
    invitation.opened! unless user_signed_in?
    prepare_page
  end

  def update
    return redirect_to(reply_page_path, status: :see_other) unless invitation.accepting_replies?

    @offer = offer
    @offer.assign_attributes(offer_params.merge(source: :supplier, submitted_at: Time.current))
    if @offer.save(context: :supplier_reply)
      invitation.reply_received!
      Notification.notify_supplier_reply!(project: invitation.approval.project)
      redirect_to reply_page_path, notice: t("supplier_reply.flash.saved"), status: :see_other
    else
      prepare_page
      render :show, status: :unprocessable_entity
    end
  end

  # A document that went with the request (plans, specifications): only one of those attached when it was sent
  def document
    entry = invitation.approval.snapshot_documents.find { |document| document["blob_id"] == params[:blob_id].to_i }
    blob = entry && ActiveStorage::Blob.find_by(id: entry["blob_id"])
    return head(:not_found) unless blob

    redirect_to rails_blob_path(blob, disposition: "attachment"), status: :see_other
  end

  # The supplier asks the buyer something: the buyer is told, answers once, and may share the answer
  def ask
    return redirect_to(reply_page_path, status: :see_other) unless invitation.accepting_replies?

    question = invitation.approval.supplier_questions.build(supplier: invitation.supplier,
                                                            body: params.dig(:question, :body).to_s.strip)
    if question.save
      Notification.notify_coalesced!(user: invitation.approval.project.user, project: invitation.approval.project,
                                     kind: :supplier_question)
      redirect_to reply_page_path, notice: t("supplier_reply.questions.sent"), status: :see_other
    else
      redirect_to reply_page_path, alert: question.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def decline
    return redirect_to(reply_page_path, status: :see_other) unless invitation.accepting_replies?

    invitation.declined_by_supplier!
    Notification.notify_supplier_reply!(project: invitation.approval.project)
    redirect_to reply_page_path, notice: t("supplier_reply.flash.declined"), status: :see_other
  end

  private

  def token
    params[:token]
  end

  # Back to the page in the language the supplier is reading it in (it is not kept in a cookie)
  def reply_page_path
    supplier_reply_path(token, lang: I18n.locale)
  end

  def invitation
    @invitation ||= RfqInvitation.includes(:supplier, approval: :project).find_by!(reply_token: token)
  end

  def offer
    @offer ||= invitation.approval.offers.find_or_initialize_by(supplier: invitation.supplier)
  end

  def prepare_page
    @offer ||= offer
    @language = I18n.locale.to_s
    @documents = invitation.approval.snapshot_documents
    @own_questions = invitation.approval.supplier_questions.where(supplier: invitation.supplier).oldest_first
    @published_questions = SupplierQuestion.published_for(invitation.approval)
    @builder = RfqInvitationBuilder.new(approval: invitation.approval, supplier: invitation.supplier,
                                        locale: I18n.locale)
  end

  def offer_params
    params.require(:offer).permit(:price, :currency, :lead_time_days, :comment, :document, group_prices: {})
  end

  # The address is a secret: not indexed, not kept in a cache, not leaked to a site the supplier clicks to
  def private_page
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Cache-Control"] = "no-store"
  end

  # The supplier's language: ?lang= (the switch on the page), else their country's (Japan: Japanese)
  def switch_locale(&)
    locale = params[:lang].presence_in(RfqInvitationBuilder::LANGUAGES) ||
             RfqInvitationBuilder.default_language(invitation.supplier)
    I18n.with_locale(locale, &)
  end

  # A wrong or old link says nothing about what exists (no redirect to the sign-in page either)
  def record_not_found
    render :gone, status: :not_found, layout: "supplier_reply"
  end
end
