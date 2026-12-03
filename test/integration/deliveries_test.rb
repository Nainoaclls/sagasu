require "test_helper"

# Once the order is placed, the buyer records when each awarded supplier delivered: on time or late against the
# lead time it announced. It shows on the supplier's track record and becomes a fact the AI can cite.
class DeliveriesTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_ready_project(user: @buyer)
    @approval = @project.submit_for_approval!(approver: create_user(role: "approver"))
    @approval.decide!(decision: "approved")
    @supplier = @project.item_groups.first.group_suppliers.first.supplier
    @offer = @approval.offers.create!(supplier: @supplier, price: 500_000, lead_time_days: 10, awarded: true,
                                      awarded_at: Time.current)
    @project.update_columns(closed_at: 20.days.ago)
    @offer.reload
    sign_in_as @buyer
  end

  test "on time or late against the order date plus the announced lead time" do
    assert_equal 10.days.ago.to_date, @offer.promised_on

    @offer.update!(delivered_on: 12.days.ago.to_date)
    assert @offer.delivered_on_time?
    @offer.update!(delivered_on: 7.days.ago.to_date)
    assert_not @offer.delivered_on_time?
    assert_equal 3, @offer.days_late
  end

  test "the buyer records the date on the order panel, and it reaches the track record and the AI facts" do
    get approval_rfq_invitations_path(@approval)
    assert_select "form[action='#{delivered_approval_offer_path(@approval, @offer)}']"

    patch delivered_approval_offer_path(@approval, @offer), params: { offer: { delivered_on: 11.days.ago.to_date } }
    assert_redirected_to approval_rfq_invitations_path(@approval, anchor: "order-title")
    follow_redirect!
    assert_select ".sg-deliveries .badge", /On time/

    card = SupplierScorecard.new(@supplier, projects: Project.where(id: @project.id))
    assert_equal [1, 1], [card.on_time, card.deliveries]
    context = Ai::SupplierContext.new(project: @project, candidates: [@supplier])
    facts = Ai::SupplierFacts.new(area: "Tokyo", context: context, projects: Project.where(id: @project.id)).for(@supplier)
    assert(facts.any? { |fact| fact.text == "Delivered on time 1 of 1 time(s)" })
  end

  test "a date in the future is refused, and nobody records before the order is placed" do
    future = 2.days.from_now.to_date
    patch delivered_approval_offer_path(@approval, @offer), params: { offer: { delivered_on: future } }
    assert_nil @offer.reload.delivered_on

    @project.update_columns(closed_at: nil)
    patch delivered_approval_offer_path(@approval, @offer), params: { offer: { delivered_on: 1.day.ago.to_date } }
    assert_nil @offer.reload.delivered_on
  end
end
