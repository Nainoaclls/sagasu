require "test_helper"

class OfferTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user(role: "buyer")
    @project = create_ready_project(user: @buyer)
    @project.update!(budget_amount: 1_000_000, budget_currency: "JPY")
    @rival = create_supplier(name: "Second Mason") # on the same group as @supplier
    @project.item_groups.first.group_suppliers.create!(supplier: @rival, selected: true)
    @project.submit_for_approval!(approver: create_user(role: "approver"))
    @approval = @project.latest_approval
    @approval.decide!(decision: "approved")
    @supplier = @project.selected_group_suppliers.where.not(supplier: @rival).first.supplier
  end

  test "one offer per approval and supplier" do
    @approval.offers.create!(supplier: @supplier, price: 500_000, currency: "JPY")
    assert_raises(ActiveRecord::RecordNotUnique) do
      @approval.offers.insert!({ approval_id: @approval.id, supplier_id: @supplier.id, price: 1,
                                 awarded: false, created_at: Time.current, updated_at: Time.current })
    end
  end

  test "award! is exclusive for the groups two offers share" do
    first_offer = @approval.offers.create!(supplier: @supplier, awarded: true)
    second_offer = @approval.offers.create!(supplier: @rival, price: 450_000)

    second_offer.award!

    assert_not first_offer.reload.awarded?
    assert second_offer.reload.awarded?
  end

  test "an offer without a price cannot be awarded" do
    offer = @approval.offers.create!(supplier: @supplier, comment: "Will quote next week")

    assert_not offer.awardable?
    assert_raises(ActiveRecord::RecordInvalid) { offer.award! }
    assert_not offer.reload.awarded?
    assert_nil offer.awarded_at
  end

  test "budget_share compares the offer to the project budget" do
    offer = @approval.offers.create!(supplier: @supplier, price: 250_000, currency: "JPY")
    assert_in_delta 0.25, offer.budget_share

    offer.update!(currency: "USD") # another currency cannot be compared to a JPY budget
    assert_nil offer.budget_share
  end

  test "validations keep an offer light but sane" do
    offer = @approval.offers.build(supplier: @supplier, price: -1)
    assert_not offer.valid?
    offer.price = 100
    offer.currency = "BTC"
    assert_not offer.valid?
    offer.currency = "JPY"
    offer.comment = "x" * 1001
    assert_not offer.valid?
    offer.comment = "ok"
    assert offer.valid?
  end
end
