require "test_helper"

# The purchase order (PDF) of the awarded offer: the project owner downloads it from the offer.
class PurchaseOrderTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(role: "buyer")
    @project = create_ready_project(user: @buyer)
    @approver = create_user(role: "approver")
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: "approved")
    @supplier = @project.selected_group_suppliers.first.supplier
    @offer = @approval.offers.create!(supplier: @supplier, price: 480_000, currency: "JPY")
  end

  test "the owner downloads the purchase order of the awarded offer" do
    @offer.award!
    sign_in_as @buyer

    get purchase_order_approval_path(@approval, format: :pdf)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF")
  end

  test "the button shows on the offer once it is awarded, not before" do
    sign_in_as @buyer

    # One order per awarded supplier: the link names the offer
    link = purchase_order_approval_path(@approval, offer_id: @offer.id, format: :pdf)
    get approval_rfq_invitation_path(@approval, @supplier)
    assert_select "a[href=?]", link, 0

    @offer.award!
    get approval_rfq_invitation_path(@approval, @supplier)
    assert_select "a[href=?]", link
  end

  test "there is no purchase order before an offer is awarded" do
    sign_in_as @buyer

    get purchase_order_approval_path(@approval, format: :pdf)

    assert_redirected_to projects_path
  end

  test "an approver and another buyer cannot download it" do
    @offer.award!

    sign_in_as @approver
    get purchase_order_approval_path(@approval, format: :pdf)
    assert_redirected_to projects_path

    sign_in_as create_user(role: "buyer")
    get purchase_order_approval_path(@approval, format: :pdf)
    assert_redirected_to projects_path
  end
end
