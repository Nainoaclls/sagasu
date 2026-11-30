require "test_helper"

# The comparison table shows the group's candidates side by side, with gaps marked "to confirm".
class SupplierComparisonTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer, client_area: "Tokyo")
    @group = @project.item_groups.create!(title: "Masonry")
    @good = create_supplier(name: "Kanto Bricks", lead_time_days: 7)
    @bare = create_supplier(name: "Bare Bones", prefecture: nil, city: nil, delivery_areas: [], monthly_capacity: nil,
                            lead_time_days: nil, certifications: [])
    @far = create_supplier(name: "Hokkaido Clay", prefecture: "Hokkaido", delivery_areas: ["Hokkaido"])
    @declined = create_supplier(name: "Declined Co")
    @group.group_suppliers.create!(supplier: @good, selected: true, source: :ai, ai_suggested: true,
                                   evidence: ["Supplies facing bricks"], missing_info: ["Lead time to confirm"])
    @group.group_suppliers.create!(supplier: @bare)
    @group.group_suppliers.create!(supplier: @far)
    @group.group_suppliers.create!(supplier: @declined, ai_suggested: true, source: :ai, feedback_reason: "Capacity too low")
    sign_in_as @buyer
  end

  test "received offers show next to the budget once the bidder list is approved" do
    @project.items.update_all(item_group_id: @group.id)
    @project.update!(budget_amount: 1_000_000, budget_currency: "JPY")
    @project.submit_for_approval!(approver: @approver)
    approval = @project.latest_approval
    approval.decide!(decision: :approved)
    approval.offers.create!(supplier: @good, price: 250_000, currency: "JPY", lead_time_days: 5)

    get item_group_comparison_path(@group)

    assert_response :success
    assert_select "td", text: /250,000/
    assert_select "td", text: /25% of the project budget/
    assert_select "td", text: /5 days/
  end

  test "an approver comparing the same group does not see the buyer's prices" do
    @project.items.update_all(item_group_id: @group.id)
    @project.submit_for_approval!(approver: @approver)
    approval = @project.latest_approval
    approval.decide!(decision: :approved)
    approval.offers.create!(supplier: @good, price: 250_000, currency: "JPY", lead_time_days: 5)

    sign_in_as @approver
    get item_group_comparison_path(@group)

    assert_response :success
    assert_select "th", text: "Kanto Bricks"
    assert_no_match(/250,000/, response.body)
    assert_select ".badge", text: /Awarded|Lowest price/, count: 0

    sign_in_as @buyer
    get item_group_comparison_path(@group)
    assert_select "td", text: /250,000/
  end

  test "the lowest price and the shortest lead time are marked, only when there is something to compare" do
    @project.items.update_all(item_group_id: @group.id)
    @project.update!(budget_amount: 1_000_000, budget_currency: "JPY")
    @project.submit_for_approval!(approver: @approver)
    approval = @project.latest_approval
    approval.decide!(decision: :approved)
    approval.offers.create!(supplier: @good, price: 250_000, currency: "JPY", lead_time_days: 9)

    get item_group_comparison_path(@group)
    assert_select ".badge", text: /Lowest price/, count: 0 # a single offer is not a comparison
    assert_select ".badge", text: /Shortest lead time/, count: 0

    approval.offers.create!(supplier: @far, price: 300_000, currency: "JPY", lead_time_days: 4)
    approval.offers.create!(supplier: @bare, price: 100, currency: "USD", lead_time_days: 12) # other currency
    get item_group_comparison_path(@group)

    assert_select ".badge", text: /Lowest price/, count: 1
    assert_select "td", text: /250,000.*Lowest price/m
    assert_select "td", text: /4 days.*Shortest lead time/m
  end

  test "the candidates with coordinates appear on a map, when a Mapbox token is set" do
    @good.update!(latitude: 35.6667, longitude: 139.8167)
    @far.update!(latitude: 43.06, longitude: 141.35)
    @declined.update!(latitude: 34.69, longitude: 135.5) # declined: not a candidate, not on the map

    previous = ENV["MAPBOX_ACCESS_TOKEN"]
    begin
      ENV["MAPBOX_ACCESS_TOKEN"] = "test-token"
      get item_group_comparison_path(@group)
      assert_select "[data-controller='map'][data-map-token-value='test-token']"
      markers = css_select("[data-controller='map']").first["data-map-markers-value"]
      assert_includes markers, "Kanto Bricks"
      assert_includes markers, "Hokkaido Clay"
      assert_not_includes markers, "Declined Co"
      assert_not_includes markers, "Bare Bones" # no coordinates

      ENV["MAPBOX_ACCESS_TOKEN"] = nil
      get item_group_comparison_path(@group)
      assert_select "[data-controller='map']", false
    ensure
      ENV["MAPBOX_ACCESS_TOKEN"] = previous
    end
  end

  test "the table lists the candidates but not declined suggestions" do
    get item_group_comparison_path(@group)

    assert_response :success
    assert_select "thead th a", 3
    assert_select "thead th a", text: "Kanto Bricks"
    assert_select "thead th a", text: "Declined Co", count: 0
    assert_select "td", text: /Supplies facing bricks/
    assert_select "td", text: /Lead time to confirm/
  end

  test "delivery is yes, not listed, or to confirm" do
    get item_group_comparison_path(@group)

    assert_select "tr:has(th[scope=row]):nth-of-type(3) td", text: /Yes/
    assert_select "tr:has(th[scope=row]):nth-of-type(3) td", text: /Not listed/
    assert_select "tr:has(th[scope=row]):nth-of-type(3) td", text: /to confirm/i
  end

  test "missing facts read to confirm, never zero" do
    get item_group_comparison_path(@group)

    assert_select "td", text: /to confirm/i
    assert_no_match(/\b0 days\b/, response.body)
  end

  test "only verified reviews feed the rating, and only those the viewer may see" do
    other = create_user(name: "Yuki Buyer")
    other_project = create_project(user: other)
    Review.create!(user: other, supplier: @good, rating: 5, comment: "Great", status: :verified)
    Review.create!(user: other, supplier: @good, rating: 1, comment: "Meh", status: :unverified)
    Review.create!(user: other, supplier: @good, rating: 5, comment: "Private", status: :verified,
                   visibility: "project", project: other_project)

    get item_group_comparison_path(@group)

    assert_select "td", text: /1 verified review/
    assert_select "td", text: /\+1 unverified review/
  end

  test "an assigned approver can compare, a stranger cannot" do
    @group.project.items.update_all(item_group_id: @group.id)
    @project.update!(status: :draft)
    create_supplier
    @group.group_suppliers.update_all(selected: true)
    @project.item_groups.reload
    @project.submit_for_approval!(approver: @approver)

    sign_in_as @approver
    get item_group_comparison_path(@group)
    assert_response :success

    sign_in_as create_user(name: "Stranger")
    get item_group_comparison_path(@group)
    assert_redirected_to projects_path
  end

  test "a group with fewer than two candidates explains why" do
    lonely = @project.item_groups.create!(title: "Steel")
    lonely.group_suppliers.create!(supplier: @good)

    get item_group_comparison_path(lonely)

    assert_response :success
    assert_select "table", 0
    assert_select ".sg-empty-compact", text: /at least two suppliers/
  end

  test "the group card links to the comparison only with two candidates" do
    get project_path(@project)
    assert_select "a[href=?]", item_group_comparison_path(@group)

    lonely = @project.item_groups.create!(title: "Steel")
    lonely.group_suppliers.create!(supplier: @good)
    get project_path(@project)
    assert_select "a[href=?]", item_group_comparison_path(lonely), 0
  end

  test "the page renders in French and Japanese" do
    get locale_path("fr")
    get item_group_comparison_path(@group)
    assert_select "h1", /Comparer les fournisseurs/

    get locale_path("ja")
    get item_group_comparison_path(@group)
    assert_select "h1", /サプライヤーを比較/
  end
end
