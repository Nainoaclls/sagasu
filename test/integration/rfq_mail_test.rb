require "test_helper"

# The buyer can send the invitation (and a reminder) from Sagasu, on a click, with the reply link.
class RfqMailTest < ActionDispatch::IntegrationTest
  setup do
    ActionMailer::Base.deliveries.clear
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer)
    group = @project.item_groups.create!(title: "Masonry")
    @project.items.update_all(item_group_id: group.id)
    @supplier = create_supplier(name: "Kanto Clayworks", email: "sales@kanto.example", country: "France")
    group.group_suppliers.create!(supplier: @supplier, selected: true)
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    sign_in_as @buyer
  end

  def deliver(kind: nil, lang: "en")
    post deliver_approval_rfq_invitation_path(@approval, @supplier, lang: lang, kind: kind)
  end

  def invitation
    @approval.rfq_invitations.find_by!(supplier: @supplier)
  end

  test "the page offers to send from Sagasu, and only before it was sent" do
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_select "form[action*=?] button", "/deliver", text: /Send from Sagasu/

    deliver
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_select "button", text: /Send from Sagasu/, count: 0
  end

  test "no button for a supplier without an address" do
    @supplier.update!(email: nil)

    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")

    assert_select "button", text: /Send from Sagasu/, count: 0
  end

  test "sending delivers one e-mail with the text and the reply link, and marks it sent" do
    assert_emails 1 do
      deliver
    end

    mail = ActionMailer::Base.deliveries.last
    assert_equal ["sales@kanto.example"], mail.to
    assert_equal [@buyer.email], mail.reply_to
    assert_match(/Aiko Buyer \(Sagasu\)/, mail[:from].to_s)
    assert_match(/Request for quotation/, mail.subject)
    reply_url = supplier_reply_url(invitation.reply_token)
    assert_includes mail.text_part.body.to_s, "Facing bricks"
    assert_includes mail.text_part.body.to_s, reply_url
    links = Nokogiri::HTML(mail.html_part.body.to_s).css("a").map { |a| a["href"] }
    assert_includes links, reply_url

    assert invitation.sent?
    assert_equal @buyer, invitation.user
    assert_match(/E-mail sent to Kanto Clayworks/, flash[:notice])
  end

  test "the text is the frozen invitation, in the language asked" do
    deliver(lang: "fr")

    mail = ActionMailer::Base.deliveries.last
    assert_match(/Appel d'offres/, mail.subject)
    assert_includes mail.text_part.body.to_s, "répondre en ligne"
  end

  test "the e-mail never carries the budget, other suppliers or prices" do
    @project.update!(budget_amount: 900_000, budget_currency: "JPY")
    @approval.offers.create!(supplier: create_supplier(name: "Rival Bricks"), price: 123_456)

    deliver

    body = ActionMailer::Base.deliveries.last.text_part.body.to_s
    assert_no_match(/900,000|900000|Rival Bricks|123,456|123456/, body)
  end

  test "an invitation is sent once" do
    deliver

    assert_no_emails { deliver }
    assert_match(/already sent/, flash[:alert])
  end

  test "a reminder goes to a supplier who was contacted and has not answered" do
    invitation_row = @approval.rfq_invitations.create!(supplier: @supplier)
    invitation_row.update!(sent_at: 5.days.ago, user: @buyer)

    assert_emails 1 do
      deliver(kind: "reminder")
    end

    mail = ActionMailer::Base.deliveries.last
    assert_includes mail.text_part.body.to_s, supplier_reply_url(invitation_row.reload.reply_token)
    assert invitation_row.reminded?
  end

  test "no reminder before the first mail, nor after an answer or a decline" do
    assert_no_emails { deliver(kind: "reminder") }
    assert_match(/only be sent to a supplier who was contacted/, flash[:alert])

    row = @approval.rfq_invitations.find_or_create_by!(supplier: @supplier)
    row.update!(sent_at: 5.days.ago)
    @approval.offers.create!(supplier: @supplier, price: 100)
    assert_no_emails { deliver(kind: "reminder") }

    @approval.offers.destroy_all
    row.update!(declined_at: Time.current)
    assert_no_emails { deliver(kind: "reminder") }
  end

  test "only the buyer who owns the project" do
    sign_in_as @approver
    assert_no_emails { deliver }

    sign_in_as create_user(name: "Stranger")
    assert_no_emails { deliver }
    assert_not @approval.rfq_invitations.exists?(supplier: @supplier, sent_at: Time.current..)
  end

  test "not once the order is placed" do
    @project.reload.update!(closed_at: Time.current)

    assert_no_emails { deliver }
  end

  test "a failed delivery is told, and the invitation is not marked sent" do
    failing = Object.new
    failing.define_singleton_method(:deliver_now) { raise Net::SMTPFatalError, "550 no" }
    fake = Object.new
    fake.define_singleton_method(:invitation) { failing }

    with_class_methods(RfqInvitationMailer, with: ->(**) { fake }) { deliver }

    assert_redirected_to approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_match(/could not be sent/, flash[:alert])
    assert_not invitation.sent?
  end

  test "without mail set up the button is gone and the action refuses" do
    Rails.configuration.x.supplier_mail = false

    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_select "button", text: /Send from Sagasu/, count: 0
    assert_no_emails { deliver }
  ensure
    Rails.configuration.x.supplier_mail = true
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/rfq_mail.en.yml")).dig("en", "rfq_mail").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/rfq_mail.#{locale}.yml"))
      assert_equal keys.sort, file.dig(locale, "rfq_mail").keys.sort, locale
    end
  end
end
