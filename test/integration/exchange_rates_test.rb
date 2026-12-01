require "test_helper"

# Rates the buyer types in: offers in another currency can then be compared with the budget. Never guessed.
class ExchangeRatesTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer, budget_amount: 1_000_000, budget_currency: "JPY")
    @group = @project.item_groups.create!(title: "Masonry")
    @project.items.update_all(item_group_id: @group.id)
    @yen = create_supplier(name: "Yen Bricks")
    @dollar = create_supplier(name: "Dollar Bricks")
    [@yen, @dollar].each { |supplier| @group.group_suppliers.create!(supplier: supplier, selected: true) }
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    sign_in_as @buyer
  end

  def rate!(rates)
    @project.update!(exchange_rates: rates)
  end

  test "a rate turns an amount into the budget currency, and without one nothing is guessed" do
    assert_equal 1, @project.budget_rate_for("JPY")
    assert_equal 1, @project.budget_rate_for(nil)
    assert_nil @project.budget_rate_for("USD")
    assert_nil @project.in_budget_currency(1_000, "USD")

    rate!("USD" => "150")

    assert_equal 150, @project.budget_rate_for("USD")
    assert_equal 150_000, @project.in_budget_currency(1_000, "USD")
    assert_nil @project.budget_rate_for("EUR")
    assert_equal 500, @project.in_budget_currency(500, "JPY")
  end

  test "blanks and the budget currency itself are dropped" do
    rate!("USD" => " ", "EUR" => "160", "JPY" => "1")

    assert_equal({ "EUR" => "160" }, @project.reload.exchange_rates)
  end

  test "a rate must be a number above zero, for a known currency" do
    ["abc", "0", "-5", "1,5"].each do |bad|
      project = Project.new(user: @buyer, title: "x", exchange_rates: { "USD" => bad })
      assert_not project.valid?, "#{bad} should be refused"
      assert project.errors.added?(:exchange_rates, :not_a_rate, currency: "USD")
    end
    project = Project.new(user: @buyer, title: "x", exchange_rates: { "GBP" => "180" })
    assert_not project.valid?
    assert project.errors.added?(:exchange_rates, :unknown_currency, currency: "GBP")
  end

  test "changing the budget currency forgets the rates, which meant something else" do
    rate!("USD" => "150")

    @project.update!(budget_currency: "USD")

    assert_empty @project.reload.exchange_rates
  end

  test "the contract in dollars is compared with a budget in yen, once the buyer typed in the rate" do
    offer = @approval.offers.create!(supplier: @dollar, price: 2_000, currency: "USD")
    offer.award!

    budget = ProjectBudget.new(@project.reload)
    assert_not budget.comparable?
    assert_not budget.convertible?

    rate!("USD" => "150")
    budget = ProjectBudget.new(@project.reload)
    assert budget.comparable?
    assert budget.converted?
    assert_equal 300_000, budget.awarded
    assert_equal "JPY", budget.awarded_currency
    assert_equal 0.3, budget.share
    assert_equal({ "USD" => 150 }, budget.rates_used)
  end

  test "a split contract in two currencies adds up with a rate, and says so" do
    project = create_project(user: @buyer, budget_amount: 1_000_000, budget_currency: "JPY",
                             materials: "Facing bricks; 10; pcs\nInterior paint; 5; L")
    bricks, paint = project.items.order(:id).to_a
    masonry = project.item_groups.create!(title: "Masonry")
    painting = project.item_groups.create!(title: "Painting")
    bricks.update!(item_group: masonry)
    paint.update!(item_group: painting)
    masonry.group_suppliers.create!(supplier: @yen, selected: true)
    painting.group_suppliers.create!(supplier: @dollar, selected: true)
    project.reload.submit_for_approval!(approver: @approver)
    approval = project.latest_approval
    approval.decide!(decision: :approved)
    approval.offers.create!(supplier: @yen, price: 400_000, currency: "JPY").award!
    approval.offers.create!(supplier: @dollar, price: 2_000, currency: "USD").award!

    budget = ProjectBudget.new(project.reload)
    assert_nil budget.awarded_currency
    assert_not budget.comparable?

    project.update!(exchange_rates: { "USD" => "150" })
    budget = ProjectBudget.new(project.reload)
    assert_equal 700_000, budget.awarded
    assert budget.converted?
    assert budget.comparable?
    assert_equal 300_000, budget.remaining
  end

  test "the order panel shows the converted gauge and the rate used, and the single award in its own currency" do
    @approval.offers.create!(supplier: @dollar, price: 2_000, currency: "USD").award!
    rate!("USD" => "150")

    get approval_rfq_invitations_path(@approval, lang: "en")

    assert_select "section[aria-labelledby=order-title]", text: /Contract awarded to Dollar Bricks at \$2,000/
    assert_select "section[aria-labelledby=order-title]", text: /converted at the rates you entered: 1 USD = ¥150/
    assert_select "[role=progressbar][aria-valuenow='30']"
    assert_select "section", text: /¥300,000 of the ¥1,000,000 budget/
  end

  test "without a rate the panel still shows no gauge and no guessed rate" do
    @approval.offers.create!(supplier: @dollar, price: 2_000, currency: "USD").award!

    get approval_rfq_invitations_path(@approval, lang: "en")

    assert_select "[role=progressbar]", count: 0
    assert_select "section", text: /not in JPY.*not compared/m
  end

  test "an offer's share of the budget follows the rate" do
    offer = @approval.offers.create!(supplier: @dollar, price: 2_000, currency: "USD")
    assert_nil offer.budget_share

    rate!("USD" => "150")

    assert_in_delta 0.3, offer.reload.budget_share
  end

  test "the cheapest offer is found across currencies with a rate, and not without" do
    @approval.offers.create!(supplier: @yen, price: 200_000, currency: "JPY")
    @approval.offers.create!(supplier: @dollar, price: 1_000, currency: "USD")

    comparison = SupplierComparison.new(@group, user: @buyer)
    assert_equal [], comparison.columns.select { |column| comparison.cheapest?(column) }, "one comparable price is no comparison"

    rate!("USD" => "150") # 1,000 USD = 150,000 yen: cheaper than 200,000 yen
    comparison = SupplierComparison.new(@group.reload, user: @buyer)
    assert_equal ["Dollar Bricks"], comparison.columns.select { |column| comparison.cheapest?(column) }.map { |column| column.supplier.name }
  end

  test "the project form offers the rates, saves them, and says what is wrong" do
    @project = create_project(user: @buyer, title: "Draft", budget_amount: 1_000_000, budget_currency: "JPY")
    get edit_project_path(@project)
    assert_select "details input[name='project[exchange_rates][USD]']"
    assert_select "details input[name='project[exchange_rates][EUR]']"

    patch project_path(@project), params: { project: { title: @project.title, exchange_rates: { "USD" => "151.5", "EUR" => "" } } }
    assert_equal({ "USD" => "151.5" }, @project.reload.exchange_rates)

    patch project_path(@project), params: { project: { title: @project.title, exchange_rates: { "USD" => "free" } } }
    assert_response :unprocessable_entity
    assert_select "details[open] p.text-danger", text: /USD must be a number above zero/
    assert_equal({ "USD" => "151.5" }, @project.reload.exchange_rates)
  end

  test "an update that does not mention the rates keeps them" do
    @project = create_project(user: @buyer, title: "Draft", budget_amount: 1_000_000, budget_currency: "JPY")
    rate!("USD" => "150")

    patch project_path(@project), params: { project: { title: "Renamed" } }

    assert_equal({ "USD" => "150" }, @project.reload.exchange_rates)
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/exchange_rates.en.yml")).dig("en", "exchange_rates").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/exchange_rates.#{locale}.yml")).dig(locale, "exchange_rates")
      assert_equal keys.sort, file.keys.sort, locale
      %w[unknown_currency not_a_rate].each do |key|
        assert I18n.exists?("activerecord.errors.models.project.attributes.exchange_rates.#{key}", locale), "#{locale} #{key}"
      end
    end
  end
end