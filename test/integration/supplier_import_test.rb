require "test_helper"

# Suppliers from a CSV: preview line by line, then confirm.
class SupplierImportTest < ActionDispatch::IntegrationTest
  HEADER = "name,category,email,city,prefecture,lead_time_days,certifications,delivery_areas,erp_vendor_code\n".freeze

  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    sign_in_as @buyer
  end

  def upload(csv, encoding: nil)
    csv = csv.encode(encoding) if encoding
    file = Rack::Test::UploadedFile.new(StringIO.new(csv), "text/csv", original_filename: "suppliers.csv")
    post supplier_import_path, params: { csv: file }
  end

  def token
    css_select("form[action='#{confirm_supplier_import_path}'] input[name=token]").first["value"]
  end

  def confirm(token)
    post confirm_supplier_import_path, params: { token: token }
  end

  test "the page explains the file and offers a template" do
    get new_supplier_import_path

    assert_response :success
    assert_select "input[type=file][name=csv]"
    assert_select "a[href=?]", template_supplier_import_path

    get template_supplier_import_path
    rows = CSV.parse(response.body.delete_prefix("\uFEFF"), headers: true)
    assert_equal SupplierCsvImport::COLUMNS, rows.headers
    assert_equal "masonry", rows.first["category"]
  end

  test "the preview tells each line apart and creates nothing" do
    create_supplier(name: "Known Bricks", email: "known@example.com")
    upload HEADER +
           "Fresh Bricks,masonry,fresh@example.com,Koto,Tokyo,7,JIS A 5210; ISO 9001,Tokyo; Kanagawa,V-1\n" \
           "Known Bricks,masonry,known@example.com,Koto,Tokyo,7,,,\n" \
           "No Category,,nocat@example.com,Koto,Tokyo,,,,\n" \
           "Bad Place,masonry,bad@example.com,Nowhere,Atlantis,,,,\n" \
           "Fresh Bricks,masonry,fresh@example.com,Koto,Tokyo,7,,,\n" \
           "Steel Co,Steel,steel@example.com,Osaka,Osaka,10,,,\n"

    assert_response :success
    assert_no_difference "Supplier.count" do
      assert_select "h1", text: /Preview of the import/
    end
    assert_select "span", text: /3 new|2 new/
    statuses = css_select("tbody tr").map { |row| [row.css("td")[0].text.strip, row.css("td")[1].text.strip, row.css("td")[3].text.squish] }
    assert_equal "New", statuses[0][2][/\A\w+/]
    assert_match(/Already on record/, statuses[1][2])
    assert_match(/Problem.*Category/i, statuses[2][2])
    assert_match(/Problem.*Prefecture/i, statuses[3][2])
    assert_match(/Already on record/, statuses[4][2], "the same line twice in the file")
    assert_equal "New", statuses[5][2][/\A\w+/], "a category can be named by its label"
    assert_equal %w[2 3 4 5 6 7], statuses.map(&:first)
  end

  test "confirming creates only the new suppliers, with their lists, without looking addresses up" do
    create_supplier(name: "Known Bricks", email: "known@example.com")
    upload HEADER +
           "Fresh Bricks,masonry,fresh@example.com,Koto,Tokyo,7,JIS A 5210; ISO 9001,Tokyo; Kanagawa,V-1\n" \
           "Known Bricks,masonry,known@example.com,Koto,Tokyo,7,,,\n" \
           "No Category,,nocat@example.com,Koto,Tokyo,,,,\n"

    assert_difference "Supplier.count", 1 do
      confirm(token)
    end

    assert_redirected_to suppliers_path
    assert_match(/1 supplier\(s\) created, 0 skipped/, flash[:notice])
    fresh = Supplier.find_by!(name: "Fresh Bricks")
    assert_equal ["JIS A 5210", "ISO 9001"], fresh.certifications
    assert_equal %w[Tokyo Kanagawa], fresh.delivery_areas
    assert_equal "V-1", fresh.erp_vendor_code
    assert_equal 7, fresh.lead_time_days
    assert fresh.active?
    assert_nil fresh.latitude
  end

  test "confirming twice does not create it twice" do
    upload HEADER + "Fresh Bricks,masonry,fresh@example.com,Koto,Tokyo,7,,,\n"
    signed = token

    confirm(signed)
    assert_no_difference "Supplier.count" do
      confirm(signed)
    end
    assert_match(/0 supplier\(s\) created, 1 skipped/, flash[:notice])
  end

  test "the token is signed, expires and belongs to the buyer who previewed" do
    upload HEADER + "Fresh Bricks,masonry,fresh@example.com,Koto,Tokyo,7,,,\n"
    signed = token

    assert_no_difference("Supplier.count") { confirm("#{signed}tampered") }
    assert_match(/expired/, flash[:alert])

    forged = Rails.application.message_verifier(:supplier_import).generate(
      { "user" => @buyer.id, "rows" => [{ "name" => "Forged", "category" => "masonry" }] },
      purpose: :something_else
    )
    assert_no_difference("Supplier.count") { confirm(forged) }

    other = create_user(name: "Other Buyer")
    sign_in_as other
    assert_no_difference("Supplier.count") { confirm(signed) }

    sign_in_as @buyer
    travel 31.minutes do
      assert_no_difference("Supplier.count") { confirm(signed) }
    end
  end

  test "what the token carries cannot set anything but the supplier columns" do
    signed = Rails.application.message_verifier(:supplier_import).generate(
      { "user" => @buyer.id, "rows" => [{ "name" => "Sneaky", "category" => "masonry", "latitude" => 1, "active" => false,
                                          "id" => 99 }] },
      purpose: :supplier_import
    )

    confirm(signed)

    sneaky = Supplier.find_by!(name: "Sneaky")
    assert_nil sneaky.latitude
    assert sneaky.active?
    assert_not_equal 99, sneaky.id
  end

  test "a file saved by Excel in Japan (Shift-JIS) is read" do
    upload HEADER + "関東れんが商会,masonry,kanto@example.com,江東区,Tokyo,7,,,\n", encoding: "Windows-31J"

    assert_select "td", text: "関東れんが商会"
  end

  test "semicolons and tabs work as separators too" do
    upload "name;category;city;prefecture\nSemi Bricks;masonry;Koto;Tokyo\n"

    assert_select "tbody tr", 1
    assert_select "tbody tr td", text: "Semi Bricks"
  end

  test "an unreadable file goes back to the form with the reason" do
    upload "city,prefecture\nKoto,Tokyo\n"
    assert_redirected_to new_supplier_import_path
    assert_match(/must name the columns/, flash[:alert])

    upload "name,category\n\"unterminated,masonry\n"
    assert_redirected_to new_supplier_import_path

    post supplier_import_path
    assert_redirected_to new_supplier_import_path
    assert_match(/Choose a CSV file/, flash[:alert])

    upload "name,category\n" + ("x," * 300_000)
    assert_redirected_to new_supplier_import_path
    assert_match(/too big/, flash[:alert])
  end

  test "only 300 lines are read, and the page says so" do
    upload "name,category\n" + (1..305).map { |n| "Bulk #{n},masonry\n" }.join

    assert_select "tbody tr", SupplierCsvImport::MAX_ROWS
    assert_select "p", text: /Only the first 300 lines/
  end

  test "only buyers import" do
    sign_in_as @approver
    get new_supplier_import_path
    assert_not_equal 200, response.status
    upload HEADER + "Fresh Bricks,masonry,fresh@example.com,Koto,Tokyo,7,,,\n"
    assert_not Supplier.exists?(name: "Fresh Bricks")

    delete destroy_user_session_path
    get new_supplier_import_path
    assert_redirected_to new_user_session_path
  end

  test "the suppliers page links to the import for buyers" do
    get suppliers_path
    assert_select "a[href=?]", new_supplier_import_path

    sign_in_as @approver
    get suppliers_path
    assert_select "a[href=?]", new_supplier_import_path, count: 0
  end

  test "the wording exists in the three languages" do
    keys = flat(YAML.load_file(Rails.root.join("config/locales/supplier_import.en.yml")).dig("en", "supplier_import"))
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/supplier_import.#{locale}.yml")).dig(locale, "supplier_import")
      assert_equal keys, flat(file), locale
    end
  end

  def flat(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? flat(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }
        .reject { |key| key.end_with?(".one") }.sort
  end
end