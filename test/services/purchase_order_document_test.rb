require "test_helper"

class PurchaseOrderDocumentTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user
    @project = create_ready_project(user: @buyer)
    @approval = @project.submit_for_approval!(approver: create_user(role: "approver"))
    @approval.decide!(decision: "approved")
    @supplier = @project.selected_group_suppliers.first.supplier
    @offer = @approval.offers.create!(supplier: @supplier, price: 480_000, currency: "JPY",
                                      lead_time_days: 10, comment: "Valid 30 days")
    @offer.award!
  end

  test "the reference ties the purchase order to the approval and the offer" do
    assert_equal "PO-#{@approval.id}-#{@offer.id}", PurchaseOrderDocument.new(@offer).reference
  end

  test "renders a PDF in every UI locale" do
    %w[en fr ja es].each do |locale|
      bytes = PurchaseOrderDocument.new(@offer, locale: locale).render
      assert bytes.start_with?("%PDF"), "#{locale} should render a PDF"
      assert bytes.bytesize > 1_000, "#{locale} PDF should not be empty"
    end
  end

  # Helvetica cannot print Japanese: the supplier's name must switch font, not crash the EN document
  test "a Japanese supplier name renders on an English document" do
    @supplier.update!(name: "株式会社サガサ建材", contact_name: "佐藤 一郎")

    assert PurchaseOrderDocument.new(@offer.reload, locale: :en).render.start_with?("%PDF")
  end

  test "a Japanese buyer name renders on the buyer hanko of a French document" do
    @buyer.update!(name: "田中 花子")

    assert PurchaseOrderDocument.new(@offer, locale: :fr).render.start_with?("%PDF")
  end

  test "the filename carries the reference and the locale" do
    document = PurchaseOrderDocument.new(@offer, locale: :ja)
    assert_equal "sagasu-purchase-order-PO-#{@approval.id}-#{@offer.id}-ja.pdf", document.filename
  end
end
