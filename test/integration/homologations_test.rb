require "test_helper"

# A supplier's certificates with their dates: recorded by buyers, read by everyone, flagged when they expire, and
# only the valid ones given to the AI as evidence.
class HomologationsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @supplier = create_supplier(name: "Kanto Clayworks")
  end

  def certificate!(name, expires_on:, issued_on: Date.current - 300)
    @supplier.homologations.create!(certificate: name, issued_on: issued_on, expires_on: expires_on)
  end

  test "the state follows the dates" do
    assert_equal :valid, certificate!("ISO 9001", expires_on: Date.current + 200).state
    assert_equal :expiring, certificate!("JIS A 5210", expires_on: Date.current + 10).state
    assert_equal :expired, certificate!("CE", expires_on: Date.current - 1).state
    assert_equal :open, certificate!("FSC", expires_on: nil).state
  end

  test "the expiry cannot come before the issue, in the model and in the database" do
    homologation = @supplier.homologations.new(certificate: "ISO", issued_on: Date.current, expires_on: Date.current - 1)

    assert_not homologation.valid?
    assert_includes homologation.errors.attribute_names, :expires_on
    assert_raises(ActiveRecord::StatementInvalid) { homologation.save!(validate: false) }
  end

  test "a buyer adds a certificate from the supplier page, and removes it" do
    sign_in_as @buyer
    get supplier_path(@supplier)
    assert_select "#homologations form"

    assert_difference -> { @supplier.homologations.count }, 1 do
      post supplier_homologations_path(@supplier), params: { homologation: {
        certificate: " ISO 9001 ", issuer: "JQA", number: "Q-1", issued_on: Date.current - 10,
        expires_on: Date.current + 365
      } }
    end
    assert_redirected_to supplier_path(@supplier, anchor: "homologations")
    homologation = @supplier.homologations.last
    assert_equal "ISO 9001", homologation.certificate
    assert_equal @buyer, homologation.user

    assert_difference -> { @supplier.homologations.count }, -1 do
      delete supplier_homologation_path(@supplier, homologation)
    end
  end

  test "with Turbo, the card is replaced and a toast says it" do
    sign_in_as @buyer

    post supplier_homologations_path(@supplier, format: :turbo_stream),
         params: { homologation: { certificate: "CE", expires_on: Date.current + 100 } }

    assert_response :success
    assert_match(/turbo-stream action="replace" target="homologations"/, response.body)
    assert_match(/Certificate “CE” added/, response.body)
  end

  test "a wrong entry keeps the form open with the error" do
    sign_in_as @buyer

    post supplier_homologations_path(@supplier, format: :turbo_stream),
         params: { homologation: { certificate: "", expires_on: Date.current } }

    assert_response :unprocessable_entity
    assert_match(/details class="mt-3" open/, response.body)
  end

  test "approvers read the certificates but cannot change them" do
    homologation = certificate!("ISO 9001", expires_on: Date.current + 100)
    sign_in_as @approver

    get supplier_path(@supplier)
    assert_select "#homologations", text: /ISO 9001/
    assert_select "#homologations form", count: 0

    assert_no_difference -> { Homologation.count } do
      post supplier_homologations_path(@supplier), params: { homologation: { certificate: "X" } }
      delete supplier_homologation_path(@supplier, homologation)
    end
  end

  test "the supplier list flags an expired or soon expiring certificate" do
    certificate!("JIS A 5210", expires_on: Date.current - 3)
    other = create_supplier(name: "Musashi Brick")
    other.homologations.create!(certificate: "ISO 9001", expires_on: Date.current + 5)
    sign_in_as @buyer

    get suppliers_path

    assert_select "article", text: /Kanto Clayworks.*Certificate expired/m
    assert_select "article", text: /Musashi Brick.*Certificate expires soon/m
  end

  test "only valid certificates become evidence for the AI" do
    certificate!("ISO 9001", expires_on: Date.current + 100)
    certificate!("CE", expires_on: Date.current - 1)
    project = create_project(user: @buyer)
    facts = Ai::SupplierFacts.new(area: "Tokyo", context: Ai::SupplierContext.new(project: project, candidates: [@supplier]),
                                  projects: Project.all)

    text = facts.for(@supplier).find { |fact| fact.id.end_with?("-homologation") }.text

    assert_match(/ISO 9001 until/, text)
    assert_no_match(/CE/, text)
  end

  test "the card speaks every language" do
    certificate!("ISO 9001", expires_on: Date.current + 100)
    sign_in_as @buyer

    { "fr" => "Certificats", "ja" => "認証・資格", "es" => "Certificados" }.each do |locale, title|
      get locale_path(locale)
      get supplier_path(@supplier)
      assert_select "#homologations h2", text: /#{title}/
    end
  end
end
