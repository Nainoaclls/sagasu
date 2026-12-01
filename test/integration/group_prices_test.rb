require "test_helper"

# An offer can price each group on its own, so the buyer can award only some of the groups to a supplier.
class GroupPricesTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer, budget_amount: 1_000_000, budget_currency: "JPY",
                              materials: "Facing bricks; 50000; pcs\nInterior paint; 900; L")
    bricks, paint = @project.items.order(:id).to_a
    @masonry = @project.item_groups.create!(title: "Masonry")
    @painting = @project.item_groups.create!(title: "Painting")
    bricks.update!(item_group: @masonry)
    paint.update!(item_group: @painting)
    @general = create_supplier(name: "General Works") # asked about both groups
    @painter = create_supplier(name: "Gamma Paint", category: "finishes")
    @masonry.group_suppliers.create!(supplier: @general, selected: true)
    @painting.group_suppliers.create!(supplier: @general, selected: true)
    @painting.group_suppliers.create!(supplier: @painter, selected: true)
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    sign_in_as @buyer
  end

  def priced_offer(masonry: 300_000, painting: 120_000)
    @approval.offers.create!(supplier: @general, currency: "JPY",
                             group_prices: { "0" => masonry.to_s, "1" => painting.to_s })
  end

  test "the total is the sum of the group prices" do
    offer = priced_offer

    assert_equal 420_000, offer.price
    assert offer.priced_by_group?
    assert_equal 120_000, offer.group_price(1)
  end

  test "blank group prices mean no price per group" do
    offer = @approval.offers.create!(supplier: @general, price: 500_000, group_prices: { "0" => "", "1" => " " })

    assert_not offer.priced_by_group?
    assert_equal 500_000, offer.price
  end

  test "a price for some groups only, or something that is not an amount, is refused" do
    partial = @approval.offers.build(supplier: @general, group_prices: { "0" => "300000" })
    assert_not partial.valid?
    assert partial.errors.added?(:group_prices, :incomplete)

    garbage = @approval.offers.build(supplier: @general, group_prices: { "0" => "abc", "1" => "10" })
    assert_not garbage.valid?
    assert garbage.errors.added?(:group_prices, :invalid)

    outside = @approval.offers.build(supplier: @general, group_prices: { "0" => "1", "1" => "2", "7" => "3" })
    assert_not outside.valid?
  end

  test "the buyer records an offer priced by group, and the page offers the fields" do
    get approval_rfq_invitation_path(@approval, @general, lang: "en")
    assert_select "input[name=?]", "offer[group_prices][0]"
    assert_select "input[name=?]", "offer[group_prices][1]"

    get approval_rfq_invitation_path(@approval, @painter, lang: "en")
    assert_select "input[name^='offer[group_prices]']", count: 0 # one group: nothing to split

    post approval_offers_path(@approval), params: { offer: { supplier_id: @general.id, currency: "JPY",
                                                             group_prices: { "0" => "300000", "1" => "120000" } } }
    assert_equal 420_000, @approval.offers.find_by!(supplier: @general).price
  end

  test "the supplier prices the groups from their link" do
    get approval_rfq_invitation_path(@approval, @general, lang: "en")
    token = @approval.rfq_invitations.find_by!(supplier: @general).reply_token
    delete destroy_user_session_path

    get supplier_reply_path(token, lang: "en")
    assert_select "input[name=?]", "offer[group_prices][0]"

    patch supplier_reply_path(token, lang: "en"),
          params: { offer: { currency: "JPY", group_prices: { "0" => "300000", "1" => "120000" } } }

    offer = @approval.offers.find_by!(supplier: @general)
    assert_equal [420_000, "supplier"], [offer.price, offer.source]
    assert_equal({ "0" => "300000", "1" => "120000" }, offer.group_prices)
  end

  test "awarding only some groups, the rest stays open and the total counts what was awarded" do
    offer = priced_offer
    offer.award!(groups: [0])

    assert_equal [0], offer.reload.awarded_scope
    assert_equal 300_000, offer.awarded_amount
    budget = ProjectBudget.new(@project.reload)
    assert_equal 300_000, budget.awarded
    assert_equal %w[Painting], budget.uncovered_titles
  end

  test "the other groups can go to another supplier" do
    offer = priced_offer
    offer.award!(groups: [0])
    painter_offer = @approval.offers.create!(supplier: @painter, price: 100_000, currency: "JPY")
    painter_offer.award!

    assert_equal [offer, painter_offer].map(&:id).sort, @project.awarded_offers.map(&:id).sort
    budget = ProjectBudget.new(@project)
    assert_equal 400_000, budget.awarded
    assert_empty budget.uncovered_titles
  end

  test "taking over some groups of an offer priced by group leaves it the others" do
    offer = priced_offer
    offer.award!
    painter_offer = @approval.offers.create!(supplier: @painter, price: 100_000, currency: "JPY")

    assert_equal [offer], painter_offer.overlapping_awards
    painter_offer.award!

    assert offer.reload.awarded?
    assert_equal [0], offer.awarded_scope
    assert_equal 300_000, offer.awarded_amount
  end

  test "an offer without group prices is withdrawn when another takes any of its groups" do
    whole = @approval.offers.create!(supplier: @general, price: 400_000, currency: "JPY")
    whole.award!
    painter_offer = @approval.offers.create!(supplier: @painter, price: 100_000, currency: "JPY")
    painter_offer.award!

    assert_not whole.reload.awarded?
    assert painter_offer.reload.awarded?
  end

  test "a partial award needs prices by group: without them the whole offer is awarded" do
    whole = @approval.offers.create!(supplier: @general, price: 400_000, currency: "JPY")
    whole.award!(groups: [0])

    assert_equal [0, 1], whole.reload.awarded_scope
    assert_empty whole.awarded_indexes
    assert_equal 400_000, whole.awarded_amount
  end

  test "the buyer awards some groups from the page" do
    offer = priced_offer

    get approval_rfq_invitation_path(@approval, @general, lang: "en")
    assert_select "form[action=?] input[name='groups[]']", award_approval_offer_path(@approval, offer), count: 2

    patch award_approval_offer_path(@approval, offer), params: { groups: ["1"] }

    assert_equal [1], offer.reload.awarded_scope
    get approval_rfq_invitation_path(@approval, @general, lang: "en")
    assert_select "p", text: /Awarded for Painting: ¥120,000/
    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "section[aria-labelledby=order-title]", text: /Contract awarded to General Works at ¥120,000/
    assert_select "section", text: /No supplier yet for: Masonry/
  end

  test "groups that make no sense are ignored, not an error" do
    offer = priced_offer

    patch award_approval_offer_path(@approval, offer), params: { groups: { "x" => "y" } }
    assert_equal [0, 1], offer.reload.awarded_scope

    offer.unaward!
    patch award_approval_offer_path(@approval, offer), params: { groups: %w[9 abc] }
    assert_equal [0, 1], offer.reload.awarded_scope
  end

  test "withdrawing the award gives the groups back" do
    offer = priced_offer
    offer.award!(groups: [0])

    patch unaward_approval_offer_path(@approval, offer)

    assert_not offer.reload.awarded?
    assert_empty offer.awarded_indexes
    assert_empty offer.awarded_scope
  end

  test "the purchase order covers only the groups awarded, at their price" do
    offer = priced_offer
    offer.award!(groups: [1])
    document = PurchaseOrderDocument.new(offer, locale: "en")

    assert_equal %w[Painting], document.send(:covered_groups).map { |group| group["title"] }
    assert_equal "120,000 JPY", document.send(:price_line)

    get purchase_order_approval_path(@approval, offer_id: offer.id, format: :pdf)
    assert_response :success
  end

  test "a supplier's link stays open for a group that is still free" do
    offer = priced_offer
    invitation = @approval.rfq_invitations.create!(supplier: @general)
    offer.award!(groups: [0])

    assert_not invitation.fully_awarded?
    assert invitation.accepting_replies?

    offer.award!
    assert invitation.reload.fully_awarded?
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/group_prices.en.yml")).dig("en", "group_prices").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/group_prices.#{locale}.yml"))
      assert_equal keys.sort, file.dig(locale, "group_prices").keys.sort, locale
    end
  end
end
