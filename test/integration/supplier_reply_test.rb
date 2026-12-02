require "test_helper"

# The supplier answers from a private link, without an account.
class SupplierReplyTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(role: "buyer", name: "Aiko Buyer")
    @project = create_ready_project(user: @buyer)
    @project.update!(budget_amount: 900_000, budget_currency: "JPY")
    @winner = create_supplier(name: "Winner Bricks") # on the same group: its award covers the supplier's group
    @project.item_groups.first.group_suppliers.create!(supplier: @winner, selected: true)
    @approver = create_user(role: "approver")
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: "approved")
    @supplier = @project.selected_group_suppliers.where.not(supplier: @winner).first.supplier
  end

  # The buyer's invitation page creates the invitation row and its link
  def reply_token
    sign_in_as @buyer
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    delete destroy_user_session_path
    @approval.rfq_invitations.find_by!(supplier: @supplier).reply_token
  end

  def reply(token, **params)
    patch supplier_reply_path(token, lang: "en"), params: { offer: params }
  end

  test "the buyer's page creates the reply link and the text ends with it" do
    sign_in_as @buyer
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")

    invitation = @approval.rfq_invitations.find_by!(supplier: @supplier)
    assert_equal 24, invitation.reply_token.length
    link = supplier_reply_url(invitation.reply_token)
    assert_select "code", text: link
    assert_select "div.bg-body-tertiary", text: /answer online, without an account: #{Regexp.escape(link)}/

    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_equal invitation.reply_token, invitation.reload.reply_token # stable: the sent text stays valid
  end

  test "an invitation made before the link existed gets its token when needed" do
    invitation = @approval.rfq_invitations.create!(supplier: @supplier)
    invitation.update_columns(reply_token: nil)

    sign_in_as @buyer
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")

    assert_equal 24, invitation.reload.reply_token.length
  end

  test "the supplier sees the request without signing in, and nothing else" do
    token = reply_token
    other = create_supplier(name: "Rival Bricks")
    @approval.offers.create!(supplier: other, price: 123_456)

    get supplier_reply_path(token, lang: "en")

    assert_response :success
    assert_select "h1", text: /Test project/
    assert_select "li", text: /Facing bricks/
    assert_select "form[action=?]", supplier_reply_path(token, lang: "en")
    assert_no_match(/900,000|900000/, response.body) # the budget
    assert_no_match(/Rival Bricks|123,456|123456/, response.body) # other suppliers and offers
    assert_no_match(/Sign out|Projects/, response.body) # no way into the buyer's app
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
    assert_match(/noindex/, response.headers["X-Robots-Tag"])
    assert_match(/no-store/, response.headers["Cache-Control"])
  end

  test "a wrong link says nothing and does not redirect to the sign-in page" do
    get supplier_reply_path("a" * 24)

    assert_response :not_found
    assert_select "h1", text: /not valid/
    assert_not Offer.exists?
  end

  test "a link too short to be a token is not even routed" do
    get "/reply/short"
    assert_response :not_found
  end

  test "the supplier sends an offer: it is recorded, the invitation counted as sent, the buyer told" do
    token = reply_token
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/quote.pdf"), "application/pdf")

    assert_difference -> { Offer.count } => 1, -> { @buyer.notifications.supplier_replied.count } => 1 do
      reply(token, price: "480000", currency: "JPY", lead_time_days: "10", comment: "Valid 30 days", document: file)
    end

    assert_redirected_to supplier_reply_path(token, lang: "en")
    follow_redirect!
    assert_select "div.alert-success", text: /received/
    offer = @approval.offers.find_by!(supplier: @supplier)
    assert_equal [480_000, "JPY", 10, "supplier"], [offer.price, offer.currency, offer.lead_time_days, offer.source]
    assert offer.submitted_at.present?
    assert offer.document.attached?
    assert @approval.rfq_invitations.find_by!(supplier: @supplier).sent?
    assert_equal :replied, RfqTracking.new(@approval).rows.first.state
  end

  test "an offer without a price is refused" do
    token = reply_token

    assert_no_difference "Offer.count" do
      reply(token, comment: "Quote follows")
    end
    assert_response :unprocessable_entity
    assert_select ".invalid-feedback, .error", text: /needed to send your offer/
  end

  test "the quote must be a PDF" do
    token = reply_token
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/quote.txt"), "text/plain")

    assert_no_difference "Offer.count" do
      reply(token, price: "10", document: file)
    end
    assert_response :unprocessable_entity
  end

  test "sending again corrects the same offer, and the buyer has one unread line, not two" do
    token = reply_token
    reply(token, price: "480000", currency: "JPY")
    reply(token, price: "450000", currency: "JPY", lead_time_days: "8")

    assert_equal 1, @approval.offers.where(supplier: @supplier).count
    assert_equal 450_000, @approval.offers.find_by!(supplier: @supplier).price
    assert_equal 1, @buyer.notifications.supplier_replied.count
  end

  test "the buyer sees where the offer came from, and the bell says a supplier replied" do
    token = reply_token
    reply(token, price: "480000", currency: "JPY")

    sign_in_as @buyer
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_select "p", text: /Sent by the supplier from their link/

    get notifications_path
    assert_select "a", text: /A supplier replied on “Test project”/
  end

  test "an offer typed by the buyer is not marked as coming from the link" do
    sign_in_as @buyer
    post approval_offers_path(@approval), params: { offer: { supplier_id: @supplier.id, price: 10 } }

    assert @approval.offers.find_by!(supplier: @supplier).from_buyer?
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_select "p", text: /Sent by the supplier from their link/, count: 0
  end

  test "the supplier can decline, and change their mind" do
    token = reply_token

    assert_difference -> { @buyer.notifications.supplier_replied.count } => 1 do
      patch decline_supplier_reply_path(token, lang: "en")
    end
    invitation = @approval.rfq_invitations.find_by!(supplier: @supplier)
    assert invitation.declined?
    assert invitation.sent?
    assert_equal :declined, RfqTracking.new(@approval).rows.first.state

    get supplier_reply_path(token, lang: "en")
    assert_select "div.alert-info", text: /cannot quote/

    reply(token, price: "100")
    assert_not invitation.reload.declined?
    assert_equal :replied, RfqTracking.new(@approval).rows.first.state
  end

  test "once the contract is awarded the link no longer takes answers, and says nothing about who won" do
    token = reply_token
    reply(token, price: "100") # answered while the request was open
    @approval.offers.create!(supplier: @winner, price: 90_000).award!

    get supplier_reply_path(token, lang: "en")
    assert_select "div.alert-success", text: /received on.*Thank you/
    assert_select "div.alert-success", text: /correct it below/, count: 0
    assert_select "form[action=?]", supplier_reply_path(token, lang: "en"), count: 0
    assert_select ".alert-secondary", text: /no longer open/
    assert_no_match(/Winner Bricks/, response.body)

    assert_no_difference "Offer.count" do
      reply(token, price: "10")
    end
    assert_redirected_to supplier_reply_path(token, lang: "en")
  end

  test "an order already placed closes the link too" do
    token = reply_token
    @project.update!(closed_at: Time.current)

    patch decline_supplier_reply_path(token, lang: "en")
    assert_not @approval.rfq_invitations.find_by!(supplier: @supplier).declined?
  end

  test "the page speaks the supplier's language and can be switched" do
    token = reply_token

    get supplier_reply_path(token) # a supplier in Japan: Japanese
    assert_select "h1", text: /見積依頼/

    get supplier_reply_path(token, lang: "fr")
    assert_select "h1", text: /Demande de prix/
    assert_select "button", text: /Envoyer mon offre/

    @supplier.update!(country: "Germany") # no language of its own: English unless asked otherwise
    get supplier_reply_path(token)
    assert_select "h1", text: /Quote request/

    # the language chosen on the page follows the supplier through the form and the redirect
    patch supplier_reply_path(token, lang: "fr"), params: { offer: { price: "10" } }
    assert_redirected_to supplier_reply_path(token, lang: "fr")
  end

  test "the invitation text carries the link in each language, reminders too" do
    builder = RfqInvitationBuilder.new(approval: @approval, supplier: @supplier, locale: "fr",
                                       reply_url: "https://sagasu.test/reply/abc")

    assert_match %r{répondre en ligne, sans compte : https://sagasu.test/reply/abc\z}, builder.body
    assert_match %r{https://sagasu.test/reply/abc\z}, builder.reminder_body
    assert_no_match(/reply\/abc/, RfqInvitationBuilder.new(approval: @approval, supplier: @supplier).body)
  end

  test "every wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/supplier_reply.en.yml")).dig("en", "supplier_reply").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/supplier_reply.#{locale}.yml"))
      assert_equal keys.sort, file.dig(locale, "supplier_reply").keys.sort, locale
    end
  end
end
