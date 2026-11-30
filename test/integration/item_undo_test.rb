require "test_helper"

# Removing a material asks no question: the answer carries a toast with an undo button, backed by a
# signed, short-lived token (nothing is stored).
class ItemUndoTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_project(user: @buyer)
    @group = @project.item_groups.create!(title: "Masonry")
    @item = @project.items.first
    @item.update!(item_group: @group, quantity: 50_000, unit_of_measure: "pcs", erp_material: "BR-100")
    sign_in_as @buyer
  end

  def token_from_toast
    css_select("turbo-stream[action=append][target=toasts] form[action='#{restore_project_items_path(@project)}'] input[name=token]")
      .first["value"]
  end

  test "the material row has no confirmation dialog any more" do
    get project_path(@project)

    assert_select "form[action=?]", item_path(@item)
    assert_select "form[action=?][data-turbo-confirm]", item_path(@item), 0
  end

  test "removing a material answers with an undo toast" do
    assert_difference "@project.items.count", -1 do
      delete item_path(@item), as: :turbo_stream
    end

    assert_response :success
    assert_select "turbo-stream[action=append][target=toasts]", text: /“#{Regexp.escape(@item.description)}” removed/
    assert_select "turbo-stream[action=append][target=toasts] form[action=?] button", restore_project_items_path(@project), text: /Undo/
    assert_turbo_stream action: :replace, target: "next_action"
  end

  test "undo brings the material back with its details and group" do
    delete item_path(@item), as: :turbo_stream
    token = token_from_toast

    assert_difference "@project.items.count", 1 do
      post restore_project_items_path(@project), params: { token: token }, as: :turbo_stream
    end

    back = @project.items.order(:id).last
    assert_equal ["Facing bricks", 50_000, "pcs", "BR-100", @group.id],
                 [back.description, back.quantity.to_i, back.unit_of_measure, back.erp_material, back.item_group_id]
    assert_select "turbo-stream[action=append][target=toasts]", text: /is back/
  end

  test "the group is dropped when it no longer exists" do
    delete item_path(@item), as: :turbo_stream
    token = token_from_toast
    @project.items.update_all(item_group_id: nil)
    @group.destroy

    post restore_project_items_path(@project), params: { token: token }, as: :turbo_stream

    assert_nil @project.items.order(:id).last.item_group_id
  end

  test "an expired or forged token restores nothing" do
    delete item_path(@item), as: :turbo_stream
    token = token_from_toast

    travel_to(Item::UNDO_WINDOW.from_now + 1.second) do
      assert_no_difference "@project.items.count" do
        post restore_project_items_path(@project), params: { token: token }, as: :turbo_stream
      end
      assert_select "turbo-stream[action=append][target=toasts]", text: /no longer available/
    end

    assert_no_difference "@project.items.count" do
      post restore_project_items_path(@project), params: { token: "forged" }, as: :turbo_stream
    end
  end

  test "a token only works on its own project" do
    delete item_path(@item), as: :turbo_stream
    token = token_from_toast
    other = create_project(user: @buyer)

    assert_no_difference "other.items.count" do
      post restore_project_items_path(other), params: { token: token }, as: :turbo_stream
    end
  end

  test "only the owner of an editable project can undo" do
    delete item_path(@item), as: :turbo_stream
    token = token_from_toast

    sign_in_as create_user(name: "Stranger")
    assert_no_difference "@project.items.count" do
      post restore_project_items_path(@project), params: { token: token }, as: :turbo_stream
    end
    assert_redirected_to projects_path

    sign_in_as @buyer
    @project.update!(status: :pending_approval)
    assert_no_difference "@project.items.count" do
      post restore_project_items_path(@project), params: { token: token }, as: :turbo_stream
    end
  end

  test "without JavaScript the plain notice and redirect remain" do
    delete item_path(@item)

    assert_redirected_to project_path(@project)
    assert_match(/removed/, flash[:notice])
  end

  test "the toast renders in French and Japanese" do
    get locale_path("fr")
    delete item_path(@item), as: :turbo_stream
    assert_select "turbo-stream[target=toasts] button", text: /Annuler/

    get locale_path("ja")
    delete item_path(@project.items.last), as: :turbo_stream
    assert_select "turbo-stream[target=toasts] button", text: /元に戻す/
  end
end
