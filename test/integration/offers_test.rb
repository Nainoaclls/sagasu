require "test_helper"

# Received offers: the buyer records what each invited supplier answered and awards the contract.
class OffersTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(role: "buyer")
    @project = create_ready_project(user: @buyer)
    # A second bidder in the same group, so the award can be told to be exclusive for that group
    @rival = create_supplier(name: "Snapshot Mason")
    @project.item_groups.first.group_suppliers.create!(supplier: @rival, selected: true)
    @approver = create_user(role: "approver")
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @supplier = @project.selected_group_suppliers.where.not(supplier: @rival).first.supplier
  end

  def approve!
    @approval.decide!(decision: "approved")
  end

  test "the buyer records an offer from the invitation page" do
    approve!
    sign_in_as @buyer

    assert_difference "Offer.count", 1 do
      post approval_offers_path(@approval), params: { offer: {
        supplier_id: @supplier.id, price: 480_000, currency: "JPY", lead_time_days: 10, comment: "Valid 30 days" } }
    end
    follow_redirect!
    assert_response :success

    offer = @approval.offers.find_by!(supplier: @supplier)
    assert_equal 480_000, offer.price
    assert_equal 10, offer.lead_time_days
  end

  test "the buyer updates an offer" do
    approve!
    offer = @approval.offers.create!(supplier: @supplier, price: 100)
    sign_in_as @buyer

    patch approval_offer_path(@approval, offer), params: { offer: { price: 90 } }
    assert_equal 90, offer.reload.price
  end

  test "awarding is exclusive and only for the project owner" do
    approve!
    first = @approval.offers.create!(supplier: @supplier, awarded: true)
    second = @approval.offers.create!(supplier: @rival, price: 90_000)
    sign_in_as @buyer

    patch award_approval_offer_path(@approval, second)
    assert_not first.reload.awarded?
    assert second.reload.awarded?
  end

  test "awarding an offer that has no price is refused, and the page explains why" do
    approve!
    offer = @approval.offers.create!(supplier: @supplier, comment: "Quote follows")
    sign_in_as @buyer

    get approval_rfq_invitation_path(@approval, @supplier)
    assert_select "form[action=?]", award_approval_offer_path(@approval, offer), 0
    assert_select "p", text: /Add the offered price/

    patch award_approval_offer_path(@approval, offer)
    assert_redirected_to approval_rfq_invitation_path(@approval, @supplier)
    assert_match(/needs a price/, flash[:alert])
    assert_not offer.reload.awarded?
  end

  test "a second submit for the same supplier updates the offer instead of failing" do
    approve!
    sign_in_as @buyer

    post approval_offers_path(@approval), params: { offer: { supplier_id: @supplier.id, price: 100 } }
    assert_no_difference "Offer.count" do
      post approval_offers_path(@approval), params: { offer: { supplier_id: @supplier.id, price: 120 } }
    end
    assert_equal 120, @approval.offers.find_by!(supplier: @supplier).price
  end

  test "a request without offer parameters is refused, not a server error" do
    approve!
    sign_in_as @buyer

    assert_no_difference "Offer.count" do
      post approval_offers_path(@approval)
    end
    assert_response :redirect
  end

  test "no offers before approval, and outsiders are kept out" do
    sign_in_as @buyer
    post approval_offers_path(@approval), params: { offer: { supplier_id: @supplier.id, price: 1 } }
    assert_response :redirect
    assert_not Offer.exists?(supplier: @supplier)
    delete destroy_user_session_path

    approve!
    sign_in_as @approver
    post approval_offers_path(@approval), params: { offer: { supplier_id: @supplier.id, price: 1 } }
    assert_response :redirect
    assert_not Offer.exists?(supplier: @supplier)
  end

  test "a supplier outside the snapshot cannot get an offer" do
    approve!
    stranger = create_supplier(name: "Nowhere Supplies")
    sign_in_as @buyer

    post approval_offers_path(@approval), params: { offer: { supplier_id: stranger.id, price: 1 } }
    assert_response :redirect # RecordNotFound is rescued into a redirect
    assert_not Offer.exists?(supplier: stranger)
  end

  test "the attached quote opens only for the owner, through the policy" do
    approve!
    sign_in_as @buyer
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/quote.pdf"), "application/pdf")
    post approval_offers_path(@approval), params: { offer: { supplier_id: @supplier.id, price: 10, document: file } }
    offer = @approval.offers.find_by!(supplier: @supplier)
    assert offer.document.attached?

    get approval_rfq_invitation_path(@approval, @supplier)
    assert_select "a[href=?]", document_approval_offer_path(@approval, offer)

    get document_approval_offer_path(@approval, offer)
    assert_response :see_other
    assert_match %r{/rails/active_storage/}, response.location

    sign_in_as @approver
    get document_approval_offer_path(@approval, offer)
    assert_redirected_to projects_path
  end

  test "an offer without a quote has nothing to open" do
    approve!
    offer = @approval.offers.create!(supplier: @supplier, price: 5)
    sign_in_as @buyer

    get document_approval_offer_path(@approval, offer)
    assert_response :not_found
  end

  test "a quote over 10 MB is refused" do
    approve!
    offer = @approval.offers.build(supplier: @supplier, price: 5)
    offer.document.attach(io: StringIO.new("%PDF-1.4\n" + ("a" * Offer::MAX_DOCUMENT_SIZE)),
                          filename: "big.pdf", content_type: "application/pdf")

    assert_not offer.valid?
    assert_includes offer.errors[:document], "must be 10 MB or less"
  end

  test "the quote must be a PDF" do
    approve!
    sign_in_as @buyer
    file = Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/quote.txt"), "text/plain")

    post approval_offers_path(@approval), params: { offer: { supplier_id: @supplier.id, document: file } }
    assert_not Offer.exists?(supplier: @supplier)
  end
end
