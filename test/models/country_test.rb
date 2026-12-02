require "test_helper"

class CountryTest < ActiveSupport::TestCase
  test "the four regions each have countries, and Japan is the home country" do
    assert_equal Country::REGIONS, Country.regions_with_countries.keys
    assert(Country.regions_with_countries.values.all?(&:any?))
    assert_equal "Japan", Country::HOME
  end

  test "a country is found by English name, code or the name in any language" do
    assert_equal "Spain", Country.find("Spain").name
    assert_equal "Spain", Country.find("es").name
    assert_equal "Spain", Country.find(" España ").name
    assert_equal "Japan", Country.find("日本").name
    assert_nil Country.find("Atlantis")
    assert_nil Country.find(nil)
  end

  test "the name is shown in the reader's language, and kept in English when unknown" do
    assert_equal "Espagne", Country.label("Spain", locale: :fr)
    assert_equal "スペイン", Country.label("Spain", locale: :ja)
    assert_equal "Atlantis", Country.label("Atlantis")
  end

  test "every country has a name in each language" do
    Country::ALL.each do |entry|
      I18n.available_locales.each do |locale|
        assert I18n.exists?("countries.names.#{entry.code}", locale), "#{entry.code} has no name in #{locale}"
      end
    end
    Country::REGIONS.each { |region| assert_predicate Country.region_label(region), :present? }
  end

  test "each country has a currency Sagasu accepts and an invitation language Sagasu writes" do
    Country::ALL.each do |entry|
      assert_includes Project::CURRENCIES, entry.currency
      assert_includes RfqInvitationBuilder::LANGUAGES, Country.language_of(entry.name)
    end
    assert_equal %w[JPY USD EUR], Project::CURRENCIES.first(3)
  end

  test "an area belongs to a country: a prefecture to Japan, a country to itself, anything else to Japan" do
    assert_equal "Japan", Country.home_of("Tokyo")
    assert_equal "Spain", Country.home_of("Spain")
    assert_equal "Japan", Country.home_of("Somewhere")
  end

  test "the areas offered are the prefectures and the countries" do
    assert_includes Country.area_options, "Tokyo"
    assert_includes Country.area_options, "Kenya"
  end

  test "money is written with a sign when one is known and with the code otherwise" do
    helper = ApplicationController.helpers

    assert_equal "¥120,000", helper.money(120_000, "JPY")
    assert_equal "£1,250.50", helper.money(1250.5, "GBP")
    assert_equal "1,200.00 AED", helper.money(1200, "AED")
    assert_equal "5,000,000 KRW", helper.money(5_000_000, "KRW")
  end
end
