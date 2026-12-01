require "test_helper"

# Every supplier's answer as a CSV for the buyer.
class OffersCsvTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer, budget_amount: 1_000_000, budget_currency: "JPY",
                              materials: "Facing bricks; 50000; pcs\nInterior paint; 900; L")
    bricks, paint = @project.items.order(:id).to_a
    masonry = @project.item_groups.create!(title: "Masonry")
    painting = @project.item_groups.create!(title: "Painting")
    bricks.update!(item_group: masonry)
    paint.update!(item_group: painting)
    @mason = create_supplier(name: "Alpha Masonry")
    @painter = create_supplier(name: "Gamma Paint", category: "finishes")
    @silent = create_supplier(name: "Silent Works")
    masonry.group_suppliers.create!(supplier: @mason, selected: true)
    painting.group_suppliers.create!(supplier: @painter, selected: true)
    painting.group_suppliers.create!(supplier: @silent, selected: true)
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    sign_in_as @buyer
  end

  def csv_rows
    get export_approval_offers_path(@approval, format: :csv)
    CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true)
  end

  test "one line per invited supplier, with its answer" do
    @approval.offers.create!(supplier: @mason, price: 300_000, currency: "JPY", lead_time_days: 9, comment: "Valid 30 days")
    offer = @approval.offers.create!(supplier: @painter, price: 120_000, currency: "JPY", source: "supplier")
    offer.award!

    rows = csv_rows

    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/attachment; filename="sagasu-offers-#{@approval.id}-en.csv"/, response.headers["Content-Disposition"])
    assert_equal ["Alpha Masonry", "Gamma Paint", "Silent Works"], rows.map { |row| row["Supplier"] }
    mason = rows.find { |row| row["Supplier"] == "Alpha Masonry" }
    assert_equal ["Answered", "Masonry", "300000", "JPY", "9", "Entered by the buyer", "No"],
                 mason.values_at("Status", "Groups asked about", "Price", "Currency", "Lead time (days)", "Source", "Awarded")
    painter = rows.find { |row| row["Supplier"] == "Gamma Paint" }
    assert_equal ["Yes", "Painting", "120000", "Sent by the supplier"],
                 painter.values_at("Awarded", "Groups awarded", "Amount awarded", "Source")
    silent = rows.find { |row| row["Supplier"] == "Silent Works" }
    assert_equal "Not contacted", silent["Status"]
    assert_nil silent["Price"]
  end

  test "it opens in Excel: a byte order mark, Japanese and commas safe" do
    @approval.offers.create!(supplier: @mason, price: 1, comment: "Hello, \"world\"\nsecond line")
    get export_approval_offers_path(@approval, format: :csv)

    assert response.body.start_with?("\uFEFF")
    assert_equal "Hello, \"world\"\nsecond line", csv_rows.first["Comment"]
  end

  test "a cell that looks like a formula stays text" do
    @mason.update!(name: "=HYPERLINK(\"http://evil.example\")")
    @approval.offers.create!(supplier: @mason, price: 1, comment: "+cmd|' /C calc'!A0")

    row = csv_rows.first

    assert_equal "'=HYPERLINK(\"http://evil.example\")", row["Supplier"]
    assert_equal "'+cmd|' /C calc'!A0", row["Comment"]
  end

  test "only the owner of the project gets it" do
    @approval.offers.create!(supplier: @mason, price: 300_000)

    sign_in_as @approver
    get export_approval_offers_path(@approval, format: :csv)
    assert_not_equal "text/csv", response.media_type

    sign_in_as create_user(name: "Stranger")
    get export_approval_offers_path(@approval, format: :csv)
    assert_not_equal "text/csv", response.media_type

    delete destroy_user_session_path
    get export_approval_offers_path(@approval, format: :csv)
    assert_response :unauthorized # Devise answers a CSV request without a sign-in page
  end

  test "not before the bidder list is approved" do
    draft = create_ready_project(user: @buyer)
    draft.submit_for_approval!(approver: @approver)

    get export_approval_offers_path(draft.latest_approval, format: :csv)

    assert_not_equal "text/csv", response.media_type
  end

  test "the page links to it, and the columns follow the language" do
    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "a[href=?]", export_approval_offers_path(@approval, format: :csv), text: /Export the answers/

    get locale_path("fr")
    get export_approval_offers_path(@approval, format: :csv)
    assert_includes response.body, "Fournisseur"
    assert_includes response.headers["Content-Disposition"], "-fr.csv"
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/offers_csv.en.yml")).dig("en", "offers_csv").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/offers_csv.#{locale}.yml"))
      assert_equal keys.sort, file.dig(locale, "offers_csv").keys.sort, locale
    end
  end
end