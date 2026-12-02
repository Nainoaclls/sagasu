require "test_helper"

# The rate form stays readable with 36 currencies (the usual ones first, the others folded away, each rate with
# the budget currency as its unit), and Enter in a field of a big form never sends it.
class ExchangeRatesFormTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    sign_in_as @buyer
  end

  def first_rows
    css_select("details > div.row:not(.mt-1) [data-exchange-rates-target=row]").map { |row| row["data-currency"] }
  end

  test "a new project shows the usual currencies first, the others folded away, each in the budget currency" do
    get new_project_path

    assert_equal %w[JPY USD EUR], first_rows
    assert_select "[data-exchange-rates-target=row][data-currency=JPY].d-none", 1
    assert_select "details details summary", text: /#{Project::CURRENCIES.size - 3} other currencies/
    assert_select "[data-exchange-rates-target=unit]", Project::CURRENCIES.size do |units|
      assert(units.all? { |unit| unit.text == "JPY" })
    end
    assert_select "input[name='project[exchange_rates][MXN]']"
  end

  test "a currency with a rate, or that an offer came in, joins the first ones" do
    project = create_project(user: @buyer, budget_currency: "EUR", exchange_rates: { "MXN" => "0.05" })

    assert_equal %w[JPY USD EUR MXN], project.rate_currency_groups.first
    get edit_project_path(project)

    assert_includes first_rows, "MXN"
    assert_select "input#project_exchange_rates_MXN[value='0.05']"
    assert_select "[data-exchange-rates-target=row][data-currency=EUR].d-none", 1
    assert_select "[data-exchange-rates-target=unit]", text: "EUR"
  end

  test "a rate typed on the new project is kept" do
    post projects_path, params: { project: { title: "Rates", client_area: "Tokyo", budget_currency: "JPY",
                                             exchange_rates: { "USD" => "150", "MXN" => "8.5", "EUR" => "" } } }

    assert_equal({ "USD" => "150", "MXN" => "8.5" }, Project.find_by!(title: "Rates").exchange_rates)
  end

  test "Enter never sends the project forms or the submission for approval: only their button does" do
    get new_project_path
    assert_select "form#new_project[data-controller=enter-guard][data-action='keydown->enter-guard#guard']"

    project = create_ready_project(user: @buyer)
    get edit_project_path(project)
    assert_select "form[data-controller=enter-guard]"

    get project_path(project)
    assert_select "form.sg-submit-form[data-controller=enter-guard]"
  end

  test "the new texts are in every language" do
    I18n.available_locales.each do |locale|
      %w[example where].each { |key| assert I18n.exists?("exchange_rates_form.#{key}", locale), "#{key} #{locale}" }
    end
  end
end
