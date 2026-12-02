require "test_helper"

# Telling the suppliers how it ended, on the buyer's click: the award notice with the purchase order, and thanks.
class OutcomeMailsTest < ActionDispatch::IntegrationTest
  setup do
    ActionMailer::Base.deliveries.clear
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer, budget_amount: 1_000_000, budget_currency: "JPY",
                              materials: "Facing bricks; 50000; pcs\nInterior paint; 900; L")
    bricks, paint = @project.items.order(:id).to_a
    @masonry = @project.item_groups.create!(title: "Masonry")
    @painting = @project.item_groups.create!(title: "Painting")
    bricks.update!(item_group: @masonry)
    paint.update!(item_group: @painting)
    @mason = create_supplier(name: "Alpha Masonry", email: "alpha@example.com", country: "Germany")
    @rival = create_supplier(name: "Beta Masonry", email: "beta@example.com", country: "Germany")
    @painter = create_supplier(name: "Gamma Paint", category: "finishes", email: "gamma@example.com", country: "Germany")
    @masonry.group_suppliers.create!(supplier: @mason, selected: true)
    @masonry.group_suppliers.create!(supplier: @rival, selected: true)
    @painting.group_suppliers.create!(supplier: @painter, selected: true)
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    sign_in_as @buyer
  end

  def offer_of(supplier, price, **attributes)
    @approval.offers.create!(supplier: supplier, price: price, currency: "JPY", **attributes)
  end

  def announce
    post announce_approval_offers_path(@approval)
  end

  def mail_to(address)
    ActionMailer::Base.deliveries.find { |mail| mail.to == [address] }
  end

  test "each awarded supplier gets the award notice with its purchase order, the others a thank-you" do
    offer_of(@mason, 300_000).award!
    offer_of(@rival, 280_000)
    offer_of(@painter, 200_000).award!

    assert_emails 3 do
      announce
    end

    award = mail_to("alpha@example.com")
    assert_match(/Purchase order — Test project/, award.subject)
    assert_includes award.text_part.body.to_s, "Masonry"
    assert_includes award.text_part.body.to_s, "¥300,000"
    assert_equal [@buyer.email], award.reply_to
    attachment = award.attachments.first
    assert_equal "application/pdf", attachment.mime_type
    assert_match(/purchase-order/, attachment.filename)
    assert attachment.body.to_s.start_with?("%PDF")

    regret = mail_to("beta@example.com")
    assert_match(/Your offer — Test project/, regret.subject)
    assert_includes regret.text_part.body.to_s, "another supplier"
    assert_empty regret.attachments
  end

  test "the award notice shows only the supplier's own groups and price" do
    offer_of(@mason, 300_000).award!
    offer_of(@painter, 200_000).award!

    announce

    body = mail_to("alpha@example.com").text_part.body.to_s
    assert_no_match(/Gamma Paint|Painting|200,000|Beta Masonry/, body)
  end

  test "each supplier is told once" do
    offer = offer_of(@mason, 300_000)
    offer.award!
    offer_of(@rival, 280_000)

    announce
    assert offer.reload.award_notified_at.present?
    assert @approval.offers.find_by(supplier: @rival).regret_notified_at.present?

    assert_no_emails { announce }
    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "section[aria-labelledby=order-title]", text: /have been told the outcome/
  end

  test "a later award reaches only the supplier not told yet" do
    first = offer_of(@mason, 300_000)
    first.award!
    announce
    ActionMailer::Base.deliveries.clear

    offer_of(@painter, 200_000).award!

    assert_emails 1 do
      announce
    end
    assert_equal ["gamma@example.com"], ActionMailer::Base.deliveries.last.to
  end

  test "a thank-you waits until every group the supplier quoted for is awarded elsewhere" do
    offer_of(@rival, 280_000)
    offer_of(@painter, 200_000).award!

    announce

    assert_nil mail_to("beta@example.com"), "Masonry is still open"
    assert_equal ["gamma@example.com"], ActionMailer::Base.deliveries.map(&:to).flatten
  end

  test "a withdrawn award is told again when it is awarded back" do
    offer = offer_of(@mason, 300_000)
    offer.award!
    announce
    assert offer.reload.award_notified_at.present?
    offer.unaward!

    assert_nil offer.reload.award_notified_at
  end

  test "a supplier without an address is skipped and counted" do
    @mason.update!(email: nil)
    offer = offer_of(@mason, 300_000)
    offer.award!
    offer_of(@painter, 200_000).award!

    assert_emails 1 do
      announce
    end
    assert_match(/1 e-mail sent/, flash[:notice])
    assert_match(/1 supplier has no e-mail address/, flash[:notice])
    assert_nil offer.reload.award_notified_at
  end

  test "a failed delivery is told and does not mark the supplier as told" do
    offer = offer_of(@mason, 300_000)
    offer.award!
    failing = Object.new
    failing.define_singleton_method(:deliver_now) { raise Net::SMTPFatalError, "550 no" }
    fake = Object.new
    fake.define_singleton_method(:award) { failing }

    with_class_methods(RfqInvitationMailer, with: ->(**) { fake }) { announce }

    assert_match(/could not be sent/, flash[:alert])
    assert_nil offer.reload.award_notified_at
  end

  test "the notice is in the supplier's language" do
    @mason.update!(country: "Japan")
    offer_of(@mason, 300_000).award!

    announce

    assert_match(/発注書/, mail_to("alpha@example.com").subject)
  end

  test "the order panel offers it, with the counts, and only to the owner while something is awarded" do
    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "form[action=?]", announce_approval_offers_path(@approval), count: 0

    offer_of(@mason, 300_000).award!
    offer_of(@rival, 280_000)
    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "form[action=?][data-turbo-confirm*='Send 1 award notice(s)'][data-turbo-confirm*='1 thank-you']",
                  announce_approval_offers_path(@approval)

    sign_in_as @approver
    assert_no_emails { announce }
    sign_in_as create_user(name: "Stranger")
    assert_no_emails { announce }
  end

  test "nothing awarded, nothing to announce" do
    offer_of(@mason, 300_000)

    assert_no_emails { announce }
  end

  test "without mail set up the button is gone and the action refuses" do
    offer_of(@mason, 300_000).award!
    Rails.configuration.x.supplier_mail = false

    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "form[action=?]", announce_approval_offers_path(@approval), count: 0
    assert_no_emails { announce }
  ensure
    Rails.configuration.x.supplier_mail = true
  end

  test "the wording exists in the three languages" do
    %w[outcome_mails rfq_outcome].each do |scope|
      keys = YAML.load_file(Rails.root.join("config/locales/outcome_mails.en.yml")).dig("en", scope)
      %w[fr ja].each do |locale|
        file = YAML.load_file(Rails.root.join("config/locales/outcome_mails.#{locale}.yml")).dig(locale, scope)
        assert_equal flat(keys), flat(file), "#{scope} #{locale}"
      end
    end
  end

  def flat(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? flat(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }
        .reject { |key| key.end_with?(".one") }.sort
  end
end