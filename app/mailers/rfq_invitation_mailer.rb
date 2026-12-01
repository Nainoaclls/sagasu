# The RFQ invitation (or its reminder) sent from Sagasu when the buyer clicks "Send": the same text the buyer
# could copy or open in their own mail app (RfqInvitationBuilder, from the frozen snapshot), with the reply
# link. Replies to the e-mail go to the buyer's own address. Nothing is sent without that click.
#
#   RfqInvitationMailer.with(invitation:, user:, language:, reply_url:).invitation.deliver_now
class RfqInvitationMailer < ApplicationMailer
  def invitation
    prepare
    deliver(@builder.subject, @builder.body)
  end

  def reminder
    prepare
    deliver(@builder.reminder_subject, @builder.reminder_body(due_on: @invitation.approval.rfq_due_on))
  end

  # The award notice, with the purchase order of what was awarded attached (PDF)
  def award
    prepare_outcome
    currency = @offer.currency.presence || @approval.project.budget_currency
    amount = ApplicationController.helpers.money(@offer.awarded_amount, currency)
    groups = @offer.scope_titles(@offer.awarded_scope).to_sentence
    body = outcome_text("award.body", groups: groups, amount: amount)
    document = PurchaseOrderDocument.new(@offer, locale: @language)
    attachments[document.filename] = { mime_type: "application/pdf", content: document.render }
    deliver_outcome(outcome_text("award.subject"), body)
  end

  # Thanks, and another supplier was chosen
  def regret
    prepare_outcome
    deliver_outcome(outcome_text("regret.subject"), outcome_text("regret.body"))
  end

  private

  def prepare_outcome
    @offer = params[:offer]
    @approval = @offer.approval
    @buyer = params[:user]
    @language = params[:language]
    @builder = RfqInvitationBuilder.new(approval: @approval, supplier: @offer.supplier, locale: @language)
  end

  def outcome_text(key, **extra)
    I18n.t("rfq_outcome.#{key}", locale: @language, supplier_name: @offer.supplier.name,
                                 rfq_reference: @builder.rfq_reference, project_title: @builder.project_title,
                                 buyer_name: @builder.buyer_name, **extra)
  end

  def deliver_outcome(subject, body)
    @body = body
    mail to: @offer.supplier.email,
         from: email_address_with_name(self.class.default[:from], "#{@buyer.name} (Sagasu)"),
         reply_to: @buyer.email, subject: subject.squish, template_name: "invitation" do |format|
      format.text
      format.html
    end
  end

  def prepare
    @invitation = params[:invitation]
    @buyer = params[:user]
    @reply_url = params[:reply_url]
    @builder = RfqInvitationBuilder.new(approval: @invitation.approval, supplier: @invitation.supplier,
                                        locale: params[:language], reply_url: @reply_url)
  end

  def deliver(subject, body)
    @body = body
    mail to: @invitation.supplier.email,
         from: email_address_with_name(self.class.default[:from], "#{@buyer.name} (Sagasu)"),
         reply_to: @buyer.email,
         subject: subject.squish, template_name: "invitation" do |format|
      format.text
      format.html
    end
  end
end
