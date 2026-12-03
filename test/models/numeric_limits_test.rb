require "test_helper"

# Numbers too large for their decimal columns are refused by validation, not by the database (a 500).
class NumericLimitsTest < ActiveSupport::TestCase
  setup do
    @project = create_project(user: create_user)
  end

  test "a budget of a trillion or more is a form error" do
    @project.budget_amount = 10**12

    assert_not @project.valid?
    assert_includes @project.errors[:budget_amount], "is too large"
    @project.budget_amount = 999_999_999_999.99
    assert @project.valid?
    assert @project.save
  end

  test "a price too large is a form error, also for a supplier's own reply" do
    offer = Offer.new(price: 10**12)
    offer.valid?

    assert_includes offer.errors[:price], "is too large"
  end

  test "a quantity too large is a form error" do
    item = @project.items.first
    item.quantity = 10**11

    assert_not item.valid?
    assert_includes item.errors[:quantity], "is too large"
  end
end
