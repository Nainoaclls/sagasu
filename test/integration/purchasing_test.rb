require "test_helper"

# The buyer's purchasing overview: what was awarded against the budgets, with whom, and how long it takes.
class PurchasingTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @alpha = create_supplier(name: "Alpha Masonry")
    @gamma = create_supplier(name: "Gamma Paint", category: "finishes")
    sign_in_as @buyer
  end

  # An approved project with one group and one supplier; the offer is awarded when a price is given
  def project_with_award(title:, supplier:, budget: 1_000_000, price: 300_000, currency: "JPY", user: @buyer)
    project = create_project(user: user, title: title, budget_amount: budget, budget_currency: "JPY")
    group = project.item_groups.create!(title: "Group of #{title}")
    project.items.update_all(item_group_id: group.id)
    group.group_suppliers.create!(supplier: supplier, selected: true)
    project.reload.submit_for_approval!(approver: @approver)
    approval = project.latest_approval
    approval.decide!(decision: :approved)
    return approval unless price

    approval.offers.create!(supplier: supplier, price: price, currency: currency).award!
    approval
  end

  test "an empty overview says so and still shows where the projects stand" do
    create_project(user: @buyer)

    get purchasing_path(locale: nil)

    assert_response :success
    assert_select "h1", text: /Purchasing overview/
    assert_select "section[aria-label='Where the projects stand'] .h3", text: "1"
    assert_select ".sg-empty-compact", text: /Nothing is awarded yet/
  end

  test "the spend, the budgets, the categories and the suppliers" do
    project_with_award(title: "Tower A", supplier: @alpha, budget: 1_000_000, price: 300_000)
    project_with_award(title: "Tower B", supplier: @gamma, budget: 500_000, price: 600_000)

    get purchasing_path

    assert_select "#spend-title + p", text: /¥900,000/
    assert_select "section", text: /¥900,000 awarded against ¥1,500,000 of budget \(2 projects\)/
    assert_select "section", text: /¥600,000 under/
    assert_select "section", text: /1 project is over its budget/
    assert_select "#budget-title ~ div tbody tr", 2
    assert_select "td.text-danger", text: "¥600,000"
    assert_select "#category-title ~ ul li", text: /Masonry/
    assert_select "#category-title ~ ul li", text: /Finishes|Paint|finish/i
    assert_select "#supplier-title ~ div tbody tr:first-child td", text: "Gamma Paint"
  end

  test "only my own projects" do
    other = create_user(name: "Other Buyer")
    project_with_award(title: "Not mine", supplier: @alpha, price: 777_000, user: other)
    project_with_award(title: "Mine", supplier: @gamma, price: 100_000)

    get purchasing_path

    assert_select "#spend-title + p", text: /¥100,000/
    assert_no_match(/777,000|Not mine|Alpha Masonry/, response.body)
  end

  test "amounts in another currency are left out, never converted" do
    project_with_award(title: "Yen one", supplier: @alpha, price: 300_000)
    project_with_award(title: "Yen two", supplier: @gamma, price: 200_000)
    project_with_award(title: "Dollar one", supplier: create_supplier(name: "Delta US"), price: 5_000, currency: "USD")

    get purchasing_path

    assert_select "#spend-title + p", text: /¥500,000/
    assert_select "p", text: /Only awards in JPY are counted/
    assert_no_match(/Delta US/, response.body)
  end

  test "a project with groups still open is marked" do
    project = create_project(user: @buyer, title: "Half", budget_amount: 1_000_000, budget_currency: "JPY",
                             materials: "Facing bricks; 10; pcs\nInterior paint; 5; L")
    bricks, paint = project.items.order(:id).to_a
    masonry = project.item_groups.create!(title: "Masonry")
    painting = project.item_groups.create!(title: "Painting")
    bricks.update!(item_group: masonry)
    paint.update!(item_group: painting)
    masonry.group_suppliers.create!(supplier: @alpha, selected: true)
    painting.group_suppliers.create!(supplier: @gamma, selected: true)
    project.reload.submit_for_approval!(approver: @approver)
    approval = project.latest_approval
    approval.decide!(decision: :approved)
    approval.offers.create!(supplier: @alpha, price: 300_000, currency: "JPY").award!

    get purchasing_path

    assert_select "span.badge", text: /groups still open/
  end

  test "the period keeps recent awards only" do
    old = project_with_award(title: "Old one", supplier: @alpha, price: 300_000)
    old.offers.first.update_columns(awarded_at: 2.years.ago)
    project_with_award(title: "Fresh one", supplier: @gamma, price: 100_000)

    get purchasing_path(period: "12m")
    assert_select "#spend-title + p", text: /¥100,000/
    assert_select "a[aria-current=true]", text: "Last 12 months"

    get purchasing_path(period: "all")
    assert_select "#spend-title + p", text: /¥400,000/

    get purchasing_path(period: "nonsense")
    assert_select "a[aria-current=true]", text: "All time"
  end

  test "how long each step takes" do
    approval = project_with_award(title: "Timed", supplier: @alpha, price: 300_000)
    base = Time.zone.local(2026, 11, 1, 9)
    approval.update_columns(created_at: base, decided_at: base + 2.days)
    invitation = approval.rfq_invitations.create!(supplier: @alpha, sent_at: base + 2.days, user: @buyer)
    offer = approval.offers.first
    offer.update_columns(created_at: base + 5.days, awarded_at: base + 6.days)

    stats = PurchasingStats.new(@buyer)

    assert_equal 2.0, stats.approval_time.days
    assert_equal 3.0, stats.reply_time.days
    assert_equal 4.0, stats.award_time.days
    assert_equal 100, stats.reply_rate
    assert_equal 1, invitation.reload.approval.rfq_invitations.count

    get purchasing_path
    assert_select "dd", text: /2.0 days\s+\(1 case\)/
    assert_select "dd", text: /100%/
    assert_no_match(/\bOn\b/, css_select("#time-title ~ dl").text)
  end

  test "suppliers who answered quickly more than once are listed" do
    stats_for_two = lambda do |title|
      approval = project_with_award(title: title, supplier: @alpha, price: 100_000)
      sent = Time.zone.local(2026, 11, 1, 9)
      approval.rfq_invitations.create!(supplier: @alpha, sent_at: sent, user: @buyer)
      approval.offers.first.update_columns(created_at: sent + 1.day)
    end
    stats_for_two.call("First")
    stats_for_two.call("Second")

    fast = PurchasingStats.new(@buyer).fastest

    assert_equal ["Alpha Masonry"], fast.map(&:name)
    assert_equal [2, 1.0], [fast.first.replies, fast.first.days]
  end

  test "only buyers" do
    sign_in_as @approver
    get purchasing_path
    assert_not_equal 200, response.status

    delete destroy_user_session_path
    get purchasing_path
    assert_redirected_to new_user_session_path
  end

  test "the projects page links to it for buyers" do
    get projects_path
    assert_select "a[href=?]", purchasing_path

    sign_in_as @approver
    get projects_path
    assert_select "a[href=?]", purchasing_path, count: 0
  end

  test "the wording exists in the three languages" do
    keys = flat(YAML.load_file(Rails.root.join("config/locales/purchasing.en.yml")).dig("en", "purchasing"))
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/purchasing.#{locale}.yml")).dig(locale, "purchasing")
      assert_equal keys, flat(file), locale
    end
  end

  def flat(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? flat(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }
        .reject { |key| key.end_with?(".one") }.sort
  end
end
