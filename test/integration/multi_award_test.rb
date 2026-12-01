require "test_helper"

# A contract can be split between suppliers: one awarded offer per group of the bidder list.
class MultiAwardTest < ActionDispatch::IntegrationTest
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
    @mason = create_supplier(name: "Alpha Masonry")
    @mason_rival = create_supplier(name: "Beta Masonry")
    @painter = create_supplier(name: "Gamma Paint", category: "finishes")
    @masonry.group_suppliers.create!(supplier: @mason, selected: true)
    @masonry.group_suppliers.create!(supplier: @mason_rival, selected: true)
    @painting.group_suppliers.create!(supplier: @painter, selected: true)
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    sign_in_as @buyer
  end

  def offer_of(supplier, price: 300_000, currency: "JPY")
    @approval.offers.create!(supplier: supplier, price: price, currency: currency, lead_time_days: 7)
  end

  test "offers for different groups are awarded together" do
    masonry_offer = offer_of(@mason)
    painting_offer = offer_of(@painter, price: 200_000)

    patch award_approval_offer_path(@approval, masonry_offer)
    patch award_approval_offer_path(@approval, painting_offer)

    assert masonry_offer.reload.awarded?
    assert painting_offer.reload.awarded?
    assert_equal [masonry_offer, painting_offer], @project.awarded_offers.to_a
    assert_equal [0], masonry_offer.scope_indexes
    assert_equal %w[Painting], painting_offer.scope_titles
  end

  test "awarding a rival for the same group takes that group over, and only that group" do
    masonry_offer = offer_of(@mason)
    rival_offer = offer_of(@mason_rival, price: 280_000)
    painting_offer = offer_of(@painter, price: 200_000)
    [masonry_offer, painting_offer].each(&:award!)

    assert_equal [masonry_offer], rival_offer.overlapping_awards
    rival_offer.award!

    assert_not masonry_offer.reload.awarded?
    assert rival_offer.reload.awarded?
    assert painting_offer.reload.awarded?
  end

  test "the award button says what it does to the others" do
    masonry_offer = offer_of(@mason)
    rival_offer = offer_of(@mason_rival)
    masonry_offer.award!

    get approval_rfq_invitation_path(@approval, @mason_rival)
    assert_select "form[action=?][data-turbo-confirm*='takes over the groups of Alpha Masonry']",
                  award_approval_offer_path(@approval, rival_offer)

    get approval_rfq_invitation_path(@approval, @painter)
    assert_no_match(/takes over the groups/, response.body)
  end

  test "the panel shows the total of the split contract against the budget" do
    offer_of(@mason, price: 300_000).award!
    offer_of(@painter, price: 200_000).award!

    get approval_rfq_invitations_path(@approval)

    assert_select "section[aria-labelledby=order-title]", text: /split between 2 suppliers, ¥500,000 in total/
    assert_select "section[aria-labelledby=order-title] li", text: /Alpha Masonry.*¥300,000.*Masonry/m
    assert_select "section[aria-labelledby=order-title] li", text: /Gamma Paint.*¥200,000.*Painting/m
    assert_select "[role=progressbar][aria-valuenow='50']"
    assert_select "section", text: /¥500,000 of the ¥1,000,000 budget.*\(50%\).*¥500,000 left/m
    assert_select "section", text: /No supplier yet for/, count: 0
  end

  test "a group nobody is awarded yet is called out, and ordering warns about it" do
    offer_of(@mason, price: 300_000).award!

    get approval_rfq_invitations_path(@approval)

    assert_select "section", text: /No supplier yet for: Painting/
    assert_select "form[action=?][data-turbo-confirm*='No supplier is awarded yet for Painting']",
                  place_order_project_path(@project)
  end

  test "a single award reads as it always did" do
    offer_of(@mason, price: 250_000).award!
    offer_of(@painter, price: 100_000)

    get approval_rfq_invitations_path(@approval)

    assert_select "section", text: /Contract awarded to Alpha Masonry at ¥250,000/
  end

  test "offers in different currencies are not added up" do
    offer_of(@mason, price: 300_000, currency: "JPY").award!
    offer_of(@painter, price: 2_000, currency: "USD").award!

    budget = ProjectBudget.new(@project.reload)
    assert_nil budget.awarded_currency
    assert_not budget.comparable?

    get approval_rfq_invitations_path(@approval)
    assert_select "[role=progressbar]", 0
    assert_select "section", text: /different currencies, so there is no total/
  end

  test "the buyer withdraws an award, until the order is placed" do
    offer = offer_of(@mason)
    offer.award!

    get approval_rfq_invitation_path(@approval, @mason)
    assert_select "form[action=?]", unaward_approval_offer_path(@approval, offer)

    patch unaward_approval_offer_path(@approval, offer)
    assert_not offer.reload.awarded?
    assert_nil offer.awarded_at

    offer.award!
    @project.reload.place_order!
    patch unaward_approval_offer_path(@approval, offer)
    assert offer.reload.awarded?, "the order is placed: reopen it first"
  end

  test "only the owner withdraws an award" do
    offer = offer_of(@mason)
    offer.award!

    sign_in_as create_user(name: "Stranger")
    patch unaward_approval_offer_path(@approval, offer)
    assert offer.reload.awarded?

    sign_in_as @approver
    patch unaward_approval_offer_path(@approval, offer)
    assert offer.reload.awarded?
  end

  test "each awarded supplier has its own purchase order" do
    masonry_offer = offer_of(@mason)
    painting_offer = offer_of(@painter, price: 200_000)
    [masonry_offer, painting_offer].each(&:award!)

    get purchase_order_approval_path(@approval, offer_id: painting_offer.id, format: :pdf)
    assert_response :success
    assert_match(/PO-#{@approval.id}-#{painting_offer.id}/, response.headers["Content-Disposition"])

    get purchase_order_approval_path(@approval, offer_id: masonry_offer.id, format: :pdf)
    assert_match(/PO-#{@approval.id}-#{masonry_offer.id}/, response.headers["Content-Disposition"])

    get purchase_order_approval_path(@approval, format: :pdf) # no choice: the first award
    assert_match(/PO-#{@approval.id}-#{masonry_offer.id}/, response.headers["Content-Disposition"])

    get approval_rfq_invitations_path(@approval)
    assert_select "section[aria-labelledby=order-title] a[href*=?]", "offer_id=#{painting_offer.id}"
  end

  test "no purchase order for an offer that was not awarded" do
    open_offer = offer_of(@mason_rival)
    offer_of(@mason).award!

    get purchase_order_approval_path(@approval, offer_id: open_offer.id, format: :pdf)

    assert_response :redirect
    assert_not_equal "application/pdf", response.media_type
  end

  test "the order names every awarded supplier" do
    offer_of(@mason).award!
    offer_of(@painter, price: 200_000).award!

    patch place_order_project_path(@project)
    assert @project.reload.closed?

    get project_activity_path(@project)
    assert_select ".sg-activity-item", text: /placed the order with Alpha Masonry and Gamma Paint/
  end

  test "a supplier's link closes once every group they were asked about is awarded" do
    offer_of(@mason).award!
    mason_invitation = @approval.rfq_invitations.create!(supplier: @mason_rival)
    painter_invitation = @approval.rfq_invitations.create!(supplier: @painter)

    assert mason_invitation.fully_awarded?, "Beta's only group went to Alpha"
    assert_not mason_invitation.accepting_replies?
    assert painter_invitation.accepting_replies?, "Painting is still open"

    offer_of(@painter, price: 200_000).award!
    assert_not painter_invitation.reload.accepting_replies?
  end

  test "the database no longer limits an approval to one awarded offer" do
    indexes = ActiveRecord::Base.connection.indexes(:offers).map(&:name)
    assert_not_includes indexes, "index_offers_on_awarded_approval"
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/multi_award.en.yml")).dig("en", "multi_award").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/multi_award.#{locale}.yml"))
      assert_equal keys.sort, file.dig(locale, "multi_award").keys.sort, locale
    end
  end
end
