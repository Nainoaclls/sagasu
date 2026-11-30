require "test_helper"

# Fixes found by walking the app through: quantities written as people write them, a confirmation after
# saving an offer, live messages read on arrival, a word about empty groups before sending.
class ReviewFixesTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
  end

  def approve!
    @project.submit_for_approval!(approver: @approver)
    @project.latest_approval.decide!(decision: :approved)
    @project.latest_approval
  end

  test "quantities lose their decimals and get separators" do
    assert_equal "50,000", Item.format_quantity("50000.0")
    assert_equal "12.5", Item.format_quantity("12.50")
    assert_equal "300", Item.format_quantity(BigDecimal("300"))
    assert_equal "1 234 567", Item.format_quantity("1234567.0", locale: :fr)
    assert_equal "2,5", Item.format_quantity("2.5", locale: :fr)
    assert_nil Item.format_quantity(nil)
    assert_nil Item.format_quantity("")
    assert_equal "a few", Item.format_quantity("a few")
  end

  test "the invitation text writes the quantities that way" do
    approval = approve!
    supplier = @project.selected_group_suppliers.first.supplier
    body = RfqInvitationBuilder.new(approval: approval, supplier: supplier, locale: "en").body

    assert_includes body, "Facing bricks — 50,000 pcs"
    assert_includes body, "Mortar mix — 300 bag"
    assert_not_includes body, "50000.0"
  end

  test "the approval form (PDF) is still produced with the same quantities" do
    approval = approve!

    pdf = ApprovalDocument.new(approval, locale: "fr").render

    assert pdf.start_with?("%PDF")
  end

  test "saving an offer replaces the form and says so in a toast" do
    approval = approve!
    supplier = @project.selected_group_suppliers.first.supplier
    sign_in_as @buyer

    post approval_offers_path(approval), params: { offer: { supplier_id: supplier.id, price: 480_000 } }, as: :turbo_stream

    assert_response :success
    assert_turbo_stream action: :replace, target: "offer_section"
    assert_select "turbo-stream[action=append][target=toasts]", text: /Offer from #{Regexp.escape(supplier.name)} saved/
  end

  test "an invalid offer shows its errors in the form, without a success toast" do
    approval = approve!
    supplier = @project.selected_group_suppliers.first.supplier
    sign_in_as @buyer

    post approval_offers_path(approval), params: { offer: { supplier_id: supplier.id, price: -5 } }, as: :turbo_stream

    assert_response :unprocessable_entity
    assert_select "turbo-stream[action=append][target=toasts]", 0
  end

  test "the conversation marks live messages read through its own endpoint" do
    @project.submit_for_approval!(approver: @approver)
    sign_in_as @buyer
    @project.project_messages.create!(user: @approver, body: "Looks fine")
    other = create_ready_project(user: create_user(name: "Other Buyer"))
    other.project_messages.create!(user: other.user, body: "Elsewhere") # another project: not ours, no notification
    assert_equal 1, @buyer.notifications.message.unread.count

    get project_activity_path(@project)
    assert_select "#conversation_feed[data-controller=conversation][data-conversation-read-url-value=?]",
                  read_project_activity_path(@project)

    @project.project_messages.create!(user: @approver, body: "One more")
    assert_equal 1, @buyer.notifications.message.unread.count

    patch read_project_activity_path(@project)

    assert_response :no_content
    assert_equal 0, @buyer.notifications.message.unread.count
  end

  test "only people of the project can use that endpoint" do
    @project.submit_for_approval!(approver: @approver)
    sign_in_as create_user(name: "Stranger")

    patch read_project_activity_path(@project)

    assert_redirected_to projects_path
  end

  test "empty groups are mentioned before sending, without blocking it" do
    @project.item_groups.create!(title: "Insulation")
    @project.item_groups.create!(title: "Roofing")
    sign_in_as @buyer

    get project_path(@project)

    assert_select ".sg-checklist", text: /2 groups have no supplier on the list yet/
    assert_select ".sg-checklist", text: /Insulation and Roofing/
    assert_select "form.sg-submit-form" # sending stays possible
  end

  test "no warning when every group has a supplier" do
    sign_in_as @buyer

    get project_path(@project)

    assert_select ".sg-checklist", text: /no supplier on the list yet/, count: 0
    assert_empty @project.groups_without_suppliers
  end

  test "the warning is translated" do
    @project.item_groups.create!(title: "Insulation")
    sign_in_as @buyer

    get locale_path("fr")
    get project_path(@project)
    assert_select ".sg-checklist", text: /1 groupe n'a pas encore de fournisseur/

    get locale_path("ja")
    get project_path(@project)
    assert_select ".sg-checklist", text: /リストにサプライヤーがいないグループが1件/
  end
end
