require "test_helper"

# Material categories and the monthly capacity read in the reader's language; the AI and stored data keep English.
class SupplierFactsTranslationTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user
    @supplier = create_supplier(name: "Kanto Clayworks", category: "masonry", monthly_capacity: 50_000,
                                capacity_unit: "bricks")
  end

  test "every category has a label in every language" do
    I18n.available_locales.each do |locale|
      (MaterialCategory.keys + [MaterialCategory::OTHER]).each do |key|
        assert I18n.exists?("material_categories.#{key}", locale), "#{key} in #{locale}"
      end
    end
  end

  test "labels and capacity follow the language, English stays for the AI" do
    assert_equal "Albañilería y ladrillos", MaterialCategory.label("masonry", locale: :es)
    assert_equal "組積・れんが", @supplier.category_label(locale: :ja)
    assert_equal "Masonry & bricks", MaterialCategory.english_label("masonry")
    assert_match %r{\A50.000 bricks / mois\z}, @supplier.capacity_label(locale: :fr) # French thousands separator
    assert_equal "50.000 bricks / mes", @supplier.capacity_label(locale: :es)
    assert_equal "月 50,000 bricks", @supplier.capacity_label(locale: :ja)
    assert_equal "50,000 bricks / month", @supplier.capacity_label(locale: :en)
    assert_equal "Other materials", MaterialCategory.label("unknown", locale: :en)
  end

  test "the supplier pages and the filters speak the reader's language" do
    sign_in_as @buyer
    get locale_path("es")

    get suppliers_path
    assert_select "select[name=category] option[value=masonry]", text: "Albañilería y ladrillos"
    assert_select "article", text: /Albañilería y ladrillos/
    assert_select "article", text: %r{50\.000 bricks / mes}

    get supplier_path(@supplier)
    assert_select ".sg-eyebrow", text: "Albañilería y ladrillos"
  end

  test "the AI and the stored evidence get English labels, whatever the screen" do
    I18n.with_locale(:ja) do
      assert_equal "Masonry & bricks", @supplier.category_label(locale: :en)
      assert_equal "50,000 bricks / month", @supplier.capacity_label(locale: :en)
      assert_equal "Masonry & bricks", MaterialCategory.english_label("masonry")
    end
  end

  test "a CSV may name a category in any language" do
    csv = "name,category\nLadrillos Uno,Albañilería y ladrillos\nBriques Deux,Maçonnerie et briques\nNo Category,Fusées\n"

    import = SupplierCsvImport.new(csv)

    assert_equal %w[masonry masonry Fusées], import.rows.map { |row| row.prepared["category"] }
    assert_equal %i[new new invalid], import.rows.map(&:status)
  end
end
