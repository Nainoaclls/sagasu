require "test_helper"

# The invitation is written in the supplier's language by default (Japanese for suppliers in Japan,
# English otherwise); the buyer can switch, and the copy and e-mail buttons follow.
class InvitationLanguageTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(role: "buyer")
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approver: create_user(role: "approver"))
    @approval = @project.latest_approval
    @approval.decide!(decision: "approved")
    @supplier = @project.selected_group_suppliers.first.supplier
    @supplier.update!(country: "Japan", email: "sales@akabane.example")
    sign_in_as @buyer
  end

  test "the builder writes the text in the language it is given" do
    ja = RfqInvitationBuilder.new(approval: @approval, supplier: @supplier, locale: "ja")
    fr = RfqInvitationBuilder.new(approval: @approval, supplier: @supplier, locale: "fr")

    assert_includes ja.body, "御中"
    assert_includes ja.subject, "見積依頼"
    assert_includes fr.body, "Bonjour"
    assert_includes fr.subject, "Appel d'offres"
    [ja, fr].each { |builder| assert_includes builder.body, @project.items.first.description }
  end

  test "the language follows the supplier's country" do
    assert_equal "ja", RfqInvitationBuilder.default_language(@supplier)
    assert_equal "fr", RfqInvitationBuilder.default_language(Supplier.new(country: "France"))
    assert_equal "es", RfqInvitationBuilder.default_language(Supplier.new(country: "Mexico"))
    assert_equal "en", RfqInvitationBuilder.default_language(Supplier.new(country: "Germany"))
    assert_equal "en", RfqInvitationBuilder.default_language(Supplier.new(country: nil))
  end

  test "a supplier in Japan gets a Japanese invitation even from an English screen" do
    get approval_rfq_invitation_path(@approval, @supplier)

    assert_response :success
    assert_includes response.body, "御中"
    assert_select "nav[aria-label='Message language'] a[aria-current=true]", text: "日本語"
    assert_select "nav[aria-label='Message language'] a", 4
  end

  test "the buyer switches language, and the copy text and the mail link follow" do
    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")

    assert_includes response.body, "Hello #{ERB::Util.html_escape(@supplier.name)}"
    assert_not_includes response.body, "御中"
    assert_select "nav[aria-label='Message language'] a[aria-current=true]", text: "English"
    assert_select "[data-clipboard-text-value*='Request for quotation']"
    assert_select "a[href*='mailto:'][href*='Request%20for%20quotation']"
  end

  test "a supplier in a country with no invitation language of its own gets English; an unknown language falls back" do
    @supplier.update!(country: "Germany")

    get approval_rfq_invitation_path(@approval, @supplier)
    assert_includes response.body, "Hello"

    get approval_rfq_invitation_path(@approval, @supplier, lang: "xx")
    assert_includes response.body, "Hello"
  end

  test "a supplier in France gets French and one in Mexico gets Spanish, whatever the buyer's screen" do
    @supplier.update!(country: "France")
    get approval_rfq_invitation_path(@approval, @supplier)
    assert_includes response.body, "Bonjour"

    @supplier.update!(country: "Mexico")
    get approval_rfq_invitation_path(@approval, @supplier)
    assert_includes response.body, "Hola"
    assert_select "nav[aria-label='Message language'] a[aria-current=true]", text: "Español"
  end

  test "the language bar is translated" do
    get locale_path("fr")
    get approval_rfq_invitation_path(@approval, @supplier)

    assert_select "nav[aria-label='Langue du message']"
  end
end
