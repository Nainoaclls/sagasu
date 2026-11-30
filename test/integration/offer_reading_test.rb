require "test_helper"

# Pasting a supplier's reply prefills the offer form; nothing is saved until the buyer saves.
class OfferReadingTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    @supplier = @project.selected_group_suppliers.first.supplier
    sign_in_as @buyer
  end

  def read_reply(text, supplier: @supplier)
    post read_approval_offers_path(@approval), params: { supplier_id: supplier.id, reply: text }, as: :turbo_stream
  end

  test "the reply is read into the form, with a note and a toast, and nothing is saved" do
    assert_no_difference "Offer.count" do
      read_reply "We offer ¥480,000 in total, lead time 10 days. Valid 30 days."
    end

    assert_response :success
    assert_turbo_stream action: :replace, target: "offer_section" do
      assert_select "input[name='offer[price]'][value='480000.0']"
      assert_select "select[name='offer[currency]'] option[selected][value=JPY]"
      assert_select "input[name='offer[lead_time_days]'][value='10']"
      assert_select ".alert", text: /Read by Sagasu's plain reader \(offline\).*Check each field/m
    end
    assert_select "turbo-stream[action=append][target=toasts]", text: /Sagasu filled in the offer/
  end

  test "an existing offer is completed, the buyer's own comment is kept" do
    offer = @approval.offers.create!(supplier: @supplier, comment: "Called them on Monday")

    read_reply "¥300,000, 7 days"

    assert_select "textarea[name='offer[comment]']", text: /Called them on Monday/
    assert_select "form[action=?]", approval_offer_path(@approval, offer)
    assert_nil offer.reload.price, "the database is untouched"
  end

  test "with AI the conditions go to the comment, after what was already there" do
    @approval.offers.create!(supplier: @supplier, comment: "Called them on Monday")
    answer = { "price" => 480_000, "currency" => "JPY", "lead_time_days" => 10, "conditions" => "Delivery to Tokyo included." }
    with_class_methods(Ai::Client, available?: true, structured: ->(**) { answer }) do
      read_reply "Our offer: 480000 yen, 10 days, delivery to Tokyo included."
    end

    assert_select "textarea[name='offer[comment]']", text: /Called them on Monday\s+Delivery to Tokyo included\./
    assert_select ".alert", text: /Read by Sagasu \(AI\)/
  end

  test "a reply with nothing in it says so and opens the paste box again" do
    read_reply "Thanks, we will come back to you."

    assert_select "turbo-stream[action=append][target=toasts]", text: /could not find a price or a lead time/
    assert_select ".alert", 0
    assert_select "details[open]"
  end

  test "an empty paste is refused without any reading" do
    assert_no_difference -> { @project.ai_runs.count } do
      read_reply "   "
    end

    assert_select "turbo-stream[action=append][target=toasts]", text: /Paste the supplier's reply first/
  end

  test "only the owner of an approved project can have a reply read" do
    sign_in_as @approver
    assert_no_difference -> { @project.ai_runs.count } do
      read_reply "¥1,000"
    end
    assert_redirected_to projects_path

    other = create_ready_project(user: @buyer)
    other.submit_for_approval!(approver: @approver) # pending, not approved
    sign_in_as @buyer
    assert_no_difference -> { other.ai_runs.count } do
      post read_approval_offers_path(other.latest_approval), params: { supplier_id: @supplier.id, reply: "¥1" }, as: :turbo_stream
    end
  end

  test "a supplier outside the bidder list cannot be read for" do
    stranger = create_supplier(name: "Nowhere Supplies")

    assert_no_difference -> { @project.ai_runs.count } do
      read_reply "¥1,000", supplier: stranger
    end
  end

  test "without JavaScript there is nothing to prefill, so it says to fill in by hand" do
    post read_approval_offers_path(@approval), params: { supplier_id: @supplier.id, reply: "¥1,000" }

    assert_redirected_to approval_rfq_invitation_path(@approval, @supplier)
    assert_match(/needs JavaScript/, flash[:alert])
  end

  test "the invitation page offers the paste box, with its privacy line" do
    get approval_rfq_invitation_path(@approval, @supplier)

    assert_select "details summary", text: /Paste the supplier's reply/
    assert_select "form[action=?] textarea[name=reply]", read_approval_offers_path(@approval)
    assert_select "details", text: /Nothing is saved until you save the offer/
  end

  test "the box and the readings are translated" do
    get locale_path("fr")
    get approval_rfq_invitation_path(@approval, @supplier)
    assert_select "details summary", text: /Coller la réponse du fournisseur/

    read_reply "Notre prix : 12 500 €, délai 2 semaines"
    assert_select ".alert", text: /Lu par le lecteur simple de Sagasu/

    get locale_path("ja")
    get approval_rfq_invitation_path(@approval, @supplier)
    assert_select "details summary", text: /サプライヤーの返信を貼り付ける/
  end

  test "reading is rate limited like the other AI actions" do
    AiRateLimit::LIMIT.times { read_reply "¥1,000" }

    assert_no_difference -> { @project.ai_runs.offer_reading.count } do
      read_reply "¥2,000"
    end
    assert_response :too_many_requests
  end
end
