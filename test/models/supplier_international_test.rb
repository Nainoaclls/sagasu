require "test_helper"

# Suppliers all over the world: the country, a free-text state outside Japan, and delivery by country.
class SupplierInternationalTest < ActiveSupport::TestCase
  def abroad(name: "Iberia Bricks", **attributes)
    create_supplier(name: name, **{ country: "Spain", city: "Valencia", prefecture: "Comunidad Valenciana",
                                    delivery_areas: %w[Spain Portugal] }.merge(attributes))
  end

  test "a supplier abroad keeps its state as written, a supplier in Japan must use a prefecture" do
    assert_predicate abroad, :persisted?

    invalid = Supplier.new(name: "X", category: "masonry", country: "Japan", prefecture: "Comunidad Valenciana")
    assert_not invalid.valid?
    assert_includes invalid.errors.attribute_names, :prefecture
  end

  test "the country must be one Sagasu knows" do
    supplier = Supplier.new(name: "X", category: "masonry", country: "Atlantis")

    assert_not supplier.valid?
    assert_includes supplier.errors.attribute_names, :country
  end

  test "delivery areas can be prefectures or countries, not made-up places" do
    assert_predicate abroad(name: "Valid"), :persisted?
    assert_not Supplier.new(name: "X", category: "masonry", country: "Spain", delivery_areas: ["Atlantis"]).valid?
  end

  test "the location names the country abroad and nothing more in Japan" do
    assert_equal "Valencia, Comunidad Valenciana, Spain", abroad.location
    assert_equal "Koto, Tokyo", create_supplier.location
    assert_equal "Singapore", create_supplier(country: "Singapore", city: "Singapore",
                                                         prefecture: "Singapore", delivery_areas: []).location
  end

  test "a supplier delivers to the countries it names, and to its own when it delivers nationwide" do
    spain = abroad(name: "Spain Nationwide", delivery_areas: [Supplier::NATIONWIDE])

    assert spain.delivers_to?("Spain")
    assert_not spain.delivers_to?("France")
    assert_not spain.delivers_to?("Tokyo")
    assert abroad(name: "Spain And Portugal").delivers_to?("Portugal")
  end

  test "searching by area finds suppliers by country, and Japan keeps working as before" do
    spain = abroad(name: "Spain Nationwide", delivery_areas: [Supplier::NATIONWIDE])
    portugal_too = abroad(name: "Spain And Portugal")
    tokyo = create_supplier(name: "Tokyo Bricks", delivery_areas: [Supplier::NATIONWIDE])

    assert_equal [portugal_too, spain].sort_by(&:id), Supplier.delivering_to("Spain").sort_by(&:id)
    assert_equal [portugal_too], Supplier.delivering_to("Portugal").to_a
    assert_equal [tokyo], Supplier.delivering_to("Osaka").to_a
    assert_includes Supplier.delivering_to("Tokyo"), tokyo
    assert_not_includes Supplier.delivering_to("Tokyo"), spain
  end

  test "suppliers can be narrowed to a region of the world" do
    spain = abroad
    korea = create_supplier(name: "Hanbit", country: "South Korea", city: "Incheon", prefecture: "Incheon",
                            delivery_areas: [])

    assert_equal [spain], Supplier.in_region("europe").to_a
    assert_equal [korea], Supplier.in_region("asia_pacific").to_a
    assert_equal [spain, korea].sort_by(&:id), Supplier.in_region("").sort_by(&:id)
  end

  test "the text search finds a supplier by its country" do
    abroad

    assert_equal ["Iberia Bricks"], Supplier.search_text("Spain").map(&:name)
  end

  test "a foreign supplier still gets coordinates from its address when it moves" do
    supplier = abroad
    assert_not supplier.in_japan?
    assert_equal "Valencia, Comunidad Valenciana, Spain", supplier.geocoding_address
  end
end
