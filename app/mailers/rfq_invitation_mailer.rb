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

  private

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
