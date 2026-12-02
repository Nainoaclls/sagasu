require "test_helper"

# Comments on one supplier of the bidder list: written by the buyer or an approver from the supplier's card,
# shown there and in the Conversation, never edited, only about a candidate of this project.
class SupplierCommentsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approver: @approver)
    @supplier = @project.selected_group_suppliers.first.supplier
  end

  def comment(body, supplier: @supplier, format: :turbo_stream)
    post project_project_messages_path(@project, format: format),
         params: { project_message: { body: body, supplier_id: supplier.id } }
  end

  test "the bidder list offers a comment box on each selected supplier" do
    sign_in_as @approver
    get project_path(@project)

    assert_select ".supplier-comments-#{@supplier.id} form textarea[name='project_message[body]']"
    assert_select ".supplier-comments-#{@supplier.id} summary", text: /Comments/
  end

  test "an approver's comment shows on the card, in the Conversation, and tells the buyer" do
    sign_in_as @approver

    assert_difference -> { @buyer.notifications.where(kind: "message").count }, 1 do
      comment("Is their capacity enough for April?")
    end

    assert_response :success
    assert_match(/turbo-stream action="replace" targets=".supplier-comments-#{@supplier.id}"/, response.body)
    assert_match(/Is their capacity enough for April\?/, response.body)
    message = @project.project_messages.last
    assert_equal @supplier, message.supplier

    get project_activity_path(@project)
    assert_select "li.sg-activity-item", text: /About #{Regexp.escape(@supplier.name)}.*capacity enough/m

    sign_in_as @buyer
    get project_path(@project)
    assert_select ".supplier-comments-#{@supplier.id} summary", text: /1 comment/
    assert_select ".supplier-comments-#{@supplier.id} li", text: /Kenji Approver.*capacity enough/m
  end

  test "without JavaScript, back to the project at that supplier" do
    sign_in_as @buyer

    comment("Called them, confirmed.", format: :html)

    assert_redirected_to project_path(@project, anchor: "supplier-comments-#{@supplier.id}")
  end

  test "a supplier that is not a candidate of the project cannot be commented on here" do
    stranger = create_supplier(name: "Elsewhere Bricks")
    sign_in_as @buyer

    assert_no_difference -> { ProjectMessage.count } do
      comment("Hello", supplier: stranger)
    end
    assert_response :unprocessable_entity
  end

  test "a blank comment is refused with a message" do
    sign_in_as @buyer

    assert_no_difference -> { ProjectMessage.count } do
      comment("  ")
    end
    assert_response :unprocessable_entity
  end

  test "people outside the project and read-only roles cannot comment" do
    outsider = create_user(name: "Other Buyer")
    sign_in_as outsider
    assert_no_difference -> { ProjectMessage.count } do
      comment("Let me in")
    end

    sign_in_as create_user(role: "auditor", name: "Mika Auditor")
    assert_no_difference -> { ProjectMessage.count } do
      comment("Read only")
    end
  end

  test "the texts are in every language" do
    I18n.available_locales.each do |locale|
      %w[empty placeholder send about].each { |key| assert I18n.exists?("supplier_comments.#{key}", locale), "#{key} #{locale}" }
    end
  end
end
