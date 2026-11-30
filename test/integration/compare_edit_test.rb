require "test_helper"

# Bringing suppliers into a comparison and taking them out, from the comparison page itself.
class CompareEditTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer, client_area: "Tokyo")
    @group = @project.item_groups.create!(title: "Masonry")
    @listed = create_supplier(name: "Kanto Bricks")
    @suggested = create_supplier(name: "Suggested Clay")
    @manual = create_supplier(name: "Manual Mason")
    @newcomer = create_supplier(name: "Newcomer Blocks")
    @listed_link = @group.group_suppliers.create!(supplier: @listed, selected: true, ai_suggested: true, source: :ai)
    @suggested_link = @group.group_suppliers.create!(supplier: @suggested, ai_suggested: true, source: :ai)
    @manual_link = @group.group_suppliers.create!(supplier: @manual, source: :search)
    sign_in_as @buyer
  end

  def go(path, **opts)
    send(opts.delete(:verb) || :get, path, as: :turbo_stream, **opts)
  end

  test "the owner sees the add box and, per supplier, the buttons that fit" do
    get item_group_comparison_path(@group)

    assert_response :success
    assert_select "#comparison #compare-add-title"
    assert_select "#comparison input[name=from][value=comparison]"
    assert_select "thead th form[action=?]", group_supplier_path(@listed_link, from: "comparison"), 1 # remove only
    assert_select "thead th form[action=?]", group_supplier_path(@manual_link, from: "comparison"), 2 # add + remove
  end

  test "nobody else gets the buttons: an approver reads, a pending project is locked" do
    @project.item_groups.first.group_suppliers.where(selected: false).delete_all
    @project.items.update_all(item_group_id: @group.id)
    @project.submit_for_approval!(approver: @approver)

    get item_group_comparison_path(@group)
    assert_select "#compare-add-title", 0, "locked while the approver decides"

    sign_in_as @approver
    get item_group_comparison_path(@group)
    assert_response :success
    assert_select "#compare-add-title", 0
    assert_select "thead th form", 0
  end

  test "the search results offer to add, keeping the comparison as their destination" do
    get suppliers_path(item_group_id: @group.id, query: "Newcomer", from: "comparison")

    assert_response :success
    assert_select "form[action=?] input[name=from][value=comparison]", item_group_group_suppliers_path(@group)
    assert_select "button", text: /Add/

    get suppliers_path(item_group_id: @group.id, query: "Newcomer")
    assert_select "input[name=from]", 0
  end

  test "adding from the comparison makes a candidate, not a bidder, and refreshes the table" do
    assert_difference -> { @group.group_suppliers.count }, 1 do
      post item_group_group_suppliers_path(@group, from: "comparison"),
           params: { group_supplier: { supplier_id: @newcomer.id } }, as: :turbo_stream
    end

    link = @group.group_suppliers.find_by!(supplier: @newcomer)
    assert_not link.selected?
    assert link.search?
    assert_turbo_stream action: :replace, target: "comparison" do
      assert_select "thead th a", text: "Newcomer Blocks"
    end
    assert_select "turbo-stream[action=append][target=toasts]", text: /Newcomer Blocks added to the comparison/
  end

  test "adding from the group card still goes straight to the bidder list" do
    post item_group_group_suppliers_path(@group), params: { group_supplier: { supplier_id: @newcomer.id } },
                                                  as: :turbo_stream

    assert @group.group_suppliers.find_by!(supplier: @newcomer).selected?
    assert_turbo_stream action: :replace, target: dom_id_of(@group)
  end

  test "a supplier already in the group cannot be added twice" do
    assert_no_difference -> { @group.group_suppliers.count } do
      post item_group_group_suppliers_path(@group, from: "comparison"),
           params: { group_supplier: { supplier_id: @manual.id } }, as: :turbo_stream
    end

    assert_select "turbo-stream[action=append][target=toasts]", text: /already/i
  end

  test "removing a supplier found by search deletes it from the group" do
    assert_difference -> { @group.group_suppliers.count }, -1 do
      delete group_supplier_path(@manual_link, from: "comparison"), as: :turbo_stream
    end

    assert_turbo_stream action: :replace, target: "comparison" do
      assert_select "thead th a", text: "Manual Mason", count: 0
    end
    assert_select "turbo-stream[action=append][target=toasts]", text: /Manual Mason removed from the comparison/
  end

  test "removing an AI suggestion keeps it as declined, and it leaves the bidder list" do
    assert_no_difference -> { GroupSupplier.count } do
      delete group_supplier_path(@listed_link, from: "comparison"), as: :turbo_stream
    end

    @listed_link.reload
    assert_not @listed_link.selected?
    assert_equal GroupSupplier::NO_REASON, @listed_link.feedback_reason
    assert @listed_link.rejected_suggestion?
    assert_equal 0, @project.reload.selected_suppliers_count
    assert_select "thead th a", text: "Kanto Bricks", count: 0
  end

  test "a reason already given when declining is kept" do
    @suggested_link.update!(feedback_reason: "Capacity too low")

    delete group_supplier_path(@suggested_link, from: "comparison"), as: :turbo_stream

    assert_equal "Capacity too low", @suggested_link.reload.feedback_reason
  end

  test "listing a candidate from the comparison puts it on the bidder list" do
    patch group_supplier_path(@manual_link, from: "comparison"),
          params: { group_supplier: { selected: true, feedback_reason: "" } }, as: :turbo_stream

    assert @manual_link.reload.selected?
    assert_turbo_stream action: :replace, target: "comparison"
    assert_select "turbo-stream[action=append][target=toasts]", text: /Manual Mason/
  end

  test "with fewer than two candidates left the page says so and still offers to add" do
    delete group_supplier_path(@manual_link, from: "comparison"), as: :turbo_stream
    delete group_supplier_path(@suggested_link, from: "comparison"), as: :turbo_stream

    assert_select "#compare-add-title"
    assert_select ".sg-empty-compact", text: /at least two|two suppliers|enough/i
  end

  test "without JavaScript removing goes back to the comparison page with a notice" do
    delete group_supplier_path(@manual_link, from: "comparison")

    assert_redirected_to item_group_comparison_path(@group)
    assert_match(/removed from the comparison/, flash[:notice])
  end

  test "only the owner of an editable project can change it from there" do
    sign_in_as @approver
    assert_no_difference -> { GroupSupplier.count } do
      delete group_supplier_path(@manual_link, from: "comparison"), as: :turbo_stream
      post item_group_group_suppliers_path(@group, from: "comparison"),
           params: { group_supplier: { supplier_id: @newcomer.id } }, as: :turbo_stream
    end

    sign_in_as @buyer
    @project.items.update_all(item_group_id: @group.id)
    @listed_link # on the list, so the project can be sent
    @project.submit_for_approval!(approver: @approver)
    assert_no_difference -> { GroupSupplier.count } do
      delete group_supplier_path(@manual_link, from: "comparison"), as: :turbo_stream
    end
  end

  test "the add box and the buttons are translated" do
    get locale_path("fr")
    get item_group_comparison_path(@group)
    assert_select "#compare-add-title", text: /Ajouter un fournisseur à comparer/
    assert_select "thead th button", text: /Retirer/

    get locale_path("ja")
    get item_group_comparison_path(@group)
    assert_select "#compare-add-title", text: /比較するサプライヤーを追加/
    assert_select "thead th button", text: /外す/
  end

  private

  def dom_id_of(record)
    ActionView::RecordIdentifier.dom_id(record)
  end
end
