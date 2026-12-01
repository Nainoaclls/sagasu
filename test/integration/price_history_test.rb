require "test_helper"

# What the buyer paid before for materials like the ones of a group.
class PriceHistoryTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @supplier = create_supplier(name: "Old Brickworks")
  end

  # An approved project with one group of the given materials; the supplier's offer is awarded
  def past_project(title, materials, price: 300_000, currency: "JPY", user: @buyer, groups: 1)
    project = create_project(user: user, title: title, materials: materials)
    group = project.item_groups.create!(title: "Masonry")
    project.items.update_all(item_group_id: group.id)
    group.group_suppliers.create!(supplier: @supplier, selected: true)
    project.reload.submit_for_approval!(approver: @approver)
    approval = project.latest_approval
    approval.decide!(decision: :approved)
    offer = approval.offers.create!(supplier: @supplier, price: price, currency: currency)
    offer.award!
    [project, offer]
  end

  def current_group(materials = "Facing bricks 210 x 100; 20000; pcs")
    project = create_project(user: @buyer, title: "Current", materials: materials)
    group = project.item_groups.create!(title: "Masonry")
    project.items.update_all(item_group_id: group.id)
    group
  end

  test "an award for a similar material shows up, with the unit price of a one-material group" do
    past_project("Last year's tower", "Facing bricks 210 x 100; 10000; pcs", price: 480_000)

    rows = PriceHistory.new(current_group, user: @buyer).rows

    assert_equal 1, rows.size
    assert_equal ["Last year's tower", "Old Brickworks", 480_000, "JPY"], [rows.first.project.title, rows.first.supplier.name,
                                                                          rows.first.amount, rows.first.currency]
    assert_equal 48, rows.first.unit_price
    assert_equal "pcs", rows.first.unit
  end

  test "different materials are not shown" do
    past_project("Steel job", "Rebar 16mm; 500; kg")

    assert_empty PriceHistory.new(current_group, user: @buyer).rows
  end

  test "a group of several materials has no unit price" do
    past_project("Big one", "Facing bricks 210 x 100; 10000; pcs\nMortar mix; 300; bag", price: 500_000)

    row = PriceHistory.new(current_group, user: @buyer).rows.first

    assert_equal 500_000, row.amount
    assert_nil row.unit_price
  end

  test "an award covering several groups with one price cannot be pinned on one: it is left out" do
    project = create_project(user: @buyer, title: "Two groups", materials: "Facing bricks 210 x 100; 10; pcs\nPaint; 5; L")
    bricks, paint = project.items.order(:id).to_a
    masonry = project.item_groups.create!(title: "Masonry")
    painting = project.item_groups.create!(title: "Painting")
    bricks.update!(item_group: masonry)
    paint.update!(item_group: painting)
    [masonry, painting].each { |group| group.group_suppliers.create!(supplier: @supplier, selected: true) }
    project.reload.submit_for_approval!(approver: @approver)
    approval = project.latest_approval
    approval.decide!(decision: :approved)
    approval.offers.create!(supplier: @supplier, price: 700_000, currency: "JPY").award!

    assert_empty PriceHistory.new(current_group, user: @buyer).rows

    approval.offers.first.update!(group_prices: { "0" => "200000", "1" => "500000" })
    assert_equal [200_000], PriceHistory.new(current_group, user: @buyer).rows.map { |row| row.amount.to_i }
  end

  test "the currency stays the one of the award, nothing is converted" do
    past_project("Dollar job", "Facing bricks 210 x 100; 100; pcs", price: 3_000, currency: "USD")

    row = PriceHistory.new(current_group, user: @buyer).rows.first

    assert_equal ["USD", 3_000], [row.currency, row.amount.to_i]
  end

  test "only my own awards, and not the project I am looking at" do
    other = create_user(name: "Other Buyer")
    past_project("Someone else's", "Facing bricks 210 x 100; 10000; pcs", user: other)
    group = current_group

    assert_empty PriceHistory.new(group, user: @buyer).rows
    assert_empty PriceHistory.new(group, user: other).rows.reject { |row| row.project.user_id == other.id }
  end

  test "the newest come first, five at most" do
    7.times do |n|
      _project, offer = past_project("Job #{n}", "Facing bricks 210 x 100; 10; pcs", price: 100_000 + n)
      offer.update_columns(awarded_at: (n + 1).months.ago)
    end

    rows = PriceHistory.new(current_group, user: @buyer).rows

    assert_equal 5, rows.size
    assert_equal ["Job 0", "Job 1", "Job 2", "Job 3", "Job 4"], rows.map { |row| row.project.title }
  end

  test "Japanese descriptions are matched too" do
    past_project("過去の案件", "耐火レンガ 230; 1000; 個")

    assert_equal 1, PriceHistory.new(current_group("耐火レンガ 230; 500; 個"), user: @buyer).rows.size
  end

  test "the comparison page shows it to the owner, with the amounts, and links to the project" do
    project, = past_project("Last year's tower", "Facing bricks 210 x 100; 10000; pcs", price: 480_000)
    group = current_group
    sign_in_as @buyer

    get item_group_comparison_path(group)

    assert_select "#price-history", text: /Past awards for similar materials/
    assert_select "#price-history a[href=?]", project_path(project), text: "Last year's tower"
    assert_select "#price-history td", text: "¥480,000"
    assert_select "#price-history td", text: %r{¥48 / pcs}
  end

  test "nothing when there is nothing to show, and nothing for someone who is not the owner" do
    past_project("Last year's tower", "Facing bricks 210 x 100; 10000; pcs")
    group = current_group
    sign_in_as @buyer
    get item_group_comparison_path(create_project_group_without_history)
    assert_select "#price-history", count: 0

    sign_in_as @approver
    group.project.submit_for_approval!(approver: @approver) if group.group_suppliers.any?
    get item_group_comparison_path(group)
    assert_no_match(/Past awards/, response.body)
  end

  def create_project_group_without_history
    current_group("Gypsum board 12mm; 100; sheet")
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/price_history.en.yml")).dig("en", "price_history").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/price_history.#{locale}.yml")).dig(locale, "price_history")
      assert_equal keys.sort, file.keys.sort, locale
    end
  end
end