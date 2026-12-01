require "test_helper"

# A supplier the company no longer works with stays on record but out of the way.
class SupplierInactiveTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_project(user: @buyer, client_area: "Tokyo")
    @group = @project.item_groups.create!(title: "Masonry")
    @project.items.update_all(item_group_id: @group.id)
    @live = create_supplier(name: "Live Bricks")
    @gone = create_supplier(name: "Gone Bricks", active: false)
    sign_in_as @buyer
  end

  test "suppliers are active unless said otherwise" do
    assert create_supplier.active?
    assert_equal [@live], Supplier.active.where(id: [@live.id, @gone.id]).to_a
  end

  test "the search leaves inactive suppliers out, unless asked" do
    get suppliers_path
    assert_select "article", text: /Live Bricks/
    assert_select "article", text: /Gone Bricks/, count: 0

    get suppliers_path(inactive: "1")
    assert_select "article", text: /Gone Bricks.*Inactive/m
    assert_select "input#inactive_filter[checked]"
  end

  test "the list to add a supplier to a group never offers an inactive one" do
    get suppliers_path(item_group_id: @group.id, query: "Bricks", inactive: "1")

    assert_select ".sg-picker-list li", text: /Live Bricks/
    assert_select ".sg-picker-list li", text: /Gone Bricks/, count: 0
  end

  test "the AI suggests active suppliers only" do
    Ai::SupplierRecommender.new(item_group: @group, user: @buyer).call

    suggested = @group.group_suppliers.reload.map(&:supplier)
    assert_includes suggested, @live
    assert_not_includes suggested, @gone
  end

  test "a supplier can be made inactive from its form, and active again" do
    get edit_supplier_path(@live)
    assert_select "input[type=checkbox][name='supplier[active]'][checked]"

    patch supplier_path(@live), params: { supplier: { active: "0" } }
    assert_not @live.reload.active?
    get supplier_path(@live)
    assert_select "h1 .badge", text: /Inactive/

    patch supplier_path(@live), params: { supplier: { active: "1" } }
    assert @live.reload.active?
  end

  test "one already in a group stays there, marked, and the bidder list warns before sending" do
    @group.group_suppliers.create!(supplier: @live, selected: true)
    @group.group_suppliers.create!(supplier: @gone, selected: true)

    get project_path(@project)

    assert_select ".sg-supplier", text: /Gone Bricks.*Inactive/m
    assert_select ".sg-checklist", text: /1 supplier on the list is no longer active.*Gone Bricks/m
    assert_select "form.sg-submit-form" # sending stays possible
    assert_equal [@gone], @project.reload.inactive_selected_suppliers
  end

  test "no warning when every supplier on the list is active" do
    @group.group_suppliers.create!(supplier: @live, selected: true)

    get project_path(@project)

    assert_select ".sg-checklist", text: /no longer active/, count: 0
  end

  test "the comparison marks an inactive candidate" do
    @group.group_suppliers.create!(supplier: @live, selected: true)
    @group.group_suppliers.create!(supplier: @gone)

    get item_group_comparison_path(@group)

    assert_select "thead th", text: /Gone Bricks.*Inactive/m
  end

  test "the wording is translated" do
    @group.group_suppliers.create!(supplier: @gone, selected: true)
    @group.group_suppliers.create!(supplier: @live, selected: true)

    get locale_path("fr")
    get project_path(@project)
    assert_select ".sg-checklist", text: /n'est plus actif/
    get edit_supplier_path(@live)
    assert_select "label", text: /Travaille toujours avec nous/

    get locale_path("ja")
    get project_path(@project)
    assert_select ".sg-checklist", text: /取引停止のサプライヤー/
  end
end
