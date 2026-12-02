require "test_helper"

# What a buyer sees and does with suppliers around the world.
class InternationalSuppliersTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    sign_in_as @buyer
  end

  test "the supplier form asks for the country, grouped by region" do
    get new_supplier_path

    assert_response :success
    assert_select "select[name='supplier[country]'] optgroup", 4
    assert_select "select[name='supplier[country]'] option[value=Spain]"
    assert_select "input[name='supplier[prefecture]'][list]"
  end

  test "a buyer adds a supplier in Spain, with its state written freely" do
    assert_difference -> { Supplier.count }, 1 do
      post suppliers_path, params: { supplier: {
        name: "Iberia Bricks", category: "masonry", country: "Spain", city: "Valencia",
        prefecture: "Comunidad Valenciana", delivery_areas: ["", "Spain", "Portugal"]
      } }
    end

    supplier = Supplier.find_by!(name: "Iberia Bricks")
    assert_equal "Spain", supplier.country
    assert_equal %w[Spain Portugal], supplier.delivery_areas
    follow_redirect!
    assert_select "li", text: /Valencia, Comunidad Valenciana, Spain/
  end

  test "an unknown country is refused" do
    assert_no_difference -> { Supplier.count } do
      post suppliers_path, params: { supplier: { name: "X", category: "masonry", country: "Atlantis" } }
    end

    assert_response :unprocessable_entity
  end

  test "the search can be narrowed to a region and shows the country in the list" do
    create_supplier(name: "Tokyo Bricks")
    create_supplier(name: "Iberia Bricks", country: "Spain", city: "Valencia", prefecture: "Comunidad Valenciana",
                    delivery_areas: ["Spain"])

    get suppliers_path, params: { region: "europe" }

    assert_response :success
    assert_select "article h2", text: /Iberia Bricks/
    assert_select "article h2", text: /Tokyo Bricks/, count: 0
    assert_select "article", text: /Valencia, Comunidad Valenciana, Spain/
    assert_select "select[name=region] option", 5
  end

  test "a project can be delivered to a country, and finds suppliers there" do
    create_supplier(name: "Iberia Bricks", country: "Spain", city: "Valencia", prefecture: "Comunidad Valenciana",
                    delivery_areas: ["Spain"])
    create_supplier(name: "Tokyo Bricks")

    get new_project_path
    assert_select "select[name='project[client_area]'] option[value=Spain]"

    get suppliers_path, params: { area: "Spain" }
    assert_select "article h2", text: /Iberia Bricks/
    assert_select "article h2", text: /Tokyo Bricks/, count: 0
  end

  test "demo suppliers wear a Demo badge in the list and on their page, others do not" do
    DemoWorld.load!
    real = create_supplier(name: "Real Bricks")
    demo = Supplier.demo.find_by!(name: "Hanbit Cement")

    get suppliers_path, params: { query: "Hanbit" }
    assert_select "article h2", text: /Hanbit Cement.*Demo/m

    get supplier_path(demo)
    assert_select "h1", text: /Demo/
    assert_select "p", text: /not a real company/

    get supplier_path(real)
    assert_select "h1", text: /Demo/, count: 0
  end

  test "the CSV template carries a country column and a foreign example" do
    get template_supplier_import_path

    rows = CSV.parse(response.body.delete_prefix("﻿"), headers: true)
    assert_includes rows.headers, "country"
    assert_equal %w[Japan Spain], rows["country"]
  end

  test "an import reads the country by name, code or any language, and the state for a supplier abroad" do
    csv = "name,category,country,state,city,delivery_areas\n" \
          "Iberia Bricks,masonry,Spain,Comunidad Valenciana,Valencia,Spain; Portugal\n" \
          "Tokyo Bricks,masonry,,Tokyo,Koto,Tokyo\n" \
          "Mexico Bricks,masonry,México,Guanajuato,León,Mexico\n" \
          "Code Bricks,masonry,FR,Occitanie,Toulouse,\n" \
          "Nowhere Bricks,masonry,Atlantis,,,\n"

    import = SupplierCsvImport.new(csv)

    assert_equal %i[new new new new invalid], import.rows.map(&:status)
    assert_equal %w[Spain Japan Mexico France], import.new_rows.map { |row| build_country(row) }
    assert_includes import.rows.last.messages.join, "Country"
  end

  def build_country(row)
    Supplier.new(row.prepared).country
  end

  test "an offer can be in a currency of another continent" do
    assert_includes Project::CURRENCIES, "AED"
    project = create_project(user: @buyer, budget_currency: "MXN")

    assert_predicate project, :valid?
  end
end
