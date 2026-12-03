require "test_helper"

# A rough budget from the buyer's own past awards, and offers well above those prices flagged.
class BudgetEstimateTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver")
    past = create_ready_project(user: @buyer)
    award!(past, price: 1_000_000)
    @project = create_ready_project(user: @buyer)
  end

  def award!(project, price:, awarded: true)
    approval = project.submit_for_approval!(approver: @approver)
    approval.decide!(decision: "approved")
    supplier = project.item_groups.first.group_suppliers.first.supplier
    approval.offers.create!(supplier: supplier, price: price, currency: "JPY", awarded: awarded,
                            awarded_at: (Time.current if awarded))
  end

  test "the estimate is what was paid before for similar materials" do
    estimate = BudgetEstimate.new(@project, user: @buyer)

    assert_equal 1_000_000, estimate.total
    assert_equal 1, estimate.lines.size
    assert_equal 1, estimate.groups_count
  end

  test "another buyer's awards never count, nor does anything without history" do
    assert_nil BudgetEstimate.new(@project, user: create_user(name: "Other Buyer")).total

    @project.items.first.update!(description: "Steel rebar")
    @project.items.second.update!(description: "Formwork panels")
    assert_nil BudgetEstimate.new(@project.reload, user: @buyer).total
  end

  test "an offer 25 % or more above past prices is flagged, a fair one is not" do
    high = award!(@project, price: 1_400_000, awarded: false)
    estimate = BudgetEstimate.new(@project, user: @buyer)
    assert_in_delta 0.4, estimate.offer_excess(high), 0.001

    high.update!(price: 1_100_000)
    assert_nil estimate.offer_excess(high)
  end

  test "the owner sees the estimate on the project page" do
    sign_in_as @buyer
    get project_path(@project)

    assert_select ".sg-project-facts li", /Past prices suggest about ¥1,000,000 \(1 of 1 group\)/
  end
end
