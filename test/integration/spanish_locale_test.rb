require "test_helper"

# Spanish is an optional UI language: it can be chosen from the switcher, kept on the account, and every text
# written for English exists in Spanish with the same placeholders (nothing falls back to English by accident).
class SpanishLocaleTest < ActionDispatch::IntegrationTest
  include SignInHelper

  APP_ROOT_FILE = "config/locales/en.yml".freeze

  def flat(hash, prefix = nil, out = {})
    hash.each do |key, value|
      path = [prefix, key].compact.join(".")
      value.is_a?(Hash) ? flat(value, path, out) : out[path] = value
    end
    out
  end

  def english_files
    Rails.root.glob("config/locales/*.en.yml").reject { |file| file.basename.to_s.start_with?("devise.", "simple_form.") } +
      [Rails.root.join(APP_ROOT_FILE)]
  end

  def spanish_file_for(english)
    return Rails.root.join("config/locales/es.yml") if english.basename.to_s == "en.yml"

    Pathname.new(english.to_s.sub(".en.yml", ".es.yml"))
  end

  test "Spanish is an available language" do
    assert_includes I18n.available_locales, :es
  end

  test "every English text has a Spanish one with the same placeholders" do
    english_files.each do |english|
      spanish = spanish_file_for(english)
      assert spanish.exist?, "#{spanish.basename} is missing"

      en = flat(YAML.load_file(english).fetch("en"))
      es = flat(YAML.load_file(spanish).fetch("es"))
      assert_empty en.keys - es.keys, "#{spanish.basename} lacks some texts"
      en.each do |key, text|
        assert_equal text.to_s.scan(/%\{\w+\}/).sort, es[key].to_s.scan(/%\{\w+\}/).sort,
                     "#{spanish.basename}: placeholders differ at #{key}"
      end
    end
  end

  test "the switcher offers Spanish and the page is then in Spanish" do
    get locale_path("es")
    follow_redirect!

    assert_select "html[lang=es]"
    assert_select "a[href=?]", locale_path("es"), text: "Español"
    assert_match "Encuentra a los proveedores adecuados", response.body
  end

  test "the language kept on the account is Spanish" do
    buyer = create_user
    buyer.update!(locale: "es")
    sign_in_as buyer

    get projects_path

    assert_select "html[lang=es]"
    assert_includes response.body, "Te damos la bienvenida, #{buyer.first_name}"
  end

  test "an unknown language is still refused" do
    get "/locale/de"

    assert_response :not_found
  end

  test "quantities are written with a space and a comma in Spanish, as in French" do
    assert_equal "47 000", Item.format_quantity("47000", locale: :es)
    assert_equal "1 250,5", Item.format_quantity("1250.5", locale: "es")
  end

  test "an invitation can be written in Spanish" do
    assert_includes RfqInvitationBuilder::LANGUAGES, "es"
  end
end
