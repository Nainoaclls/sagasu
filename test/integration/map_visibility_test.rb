require "test_helper"

# The map must be seen. A card with .sg-reveal is transparent until a reveal controller around it shows it
# (.js .sg-reveal { opacity: 0 }): the map card once had the class with no controller around it, so it was
# invisible for everyone whose system does not ask for reduced motion, on every page that has a map.
class MapVisibilityTest < ActionDispatch::IntegrationTest
  setup do
    @original_token = ENV.fetch("MAPBOX_ACCESS_TOKEN", nil)
    ENV["MAPBOX_ACCESS_TOKEN"] = "pk.test-token"
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @supplier = @project.selected_group_suppliers.first.supplier
    @supplier.update_columns(latitude: 35.68, longitude: 139.76)
    @group = @project.item_groups.first
    @other = create_supplier(name: "Other Bricks")
    @other.update_columns(latitude: 35.7, longitude: 139.8)
    @group.group_suppliers.create!(supplier: @other)
    sign_in_as @buyer
  end

  teardown do
    @original_token ? ENV["MAPBOX_ACCESS_TOKEN"] = @original_token : ENV.delete("MAPBOX_ACCESS_TOKEN")
  end

  # Elements that are transparent until revealed, and have nothing around them to reveal them
  def unrevealed
    css_select(".sg-reveal").reject do |node|
      [node, *node.ancestors].any? { |element| element.respond_to?(:[]) && element["data-controller"].to_s.split.include?("reveal") }
    end
  end

  test "the suppliers page shows its map, and the card is not waiting for an animation" do
    get suppliers_path

    assert_select ".sg-map[data-controller=map][data-map-token-value='pk.test-token']"
    assert_select ".card:has(.sg-map).sg-reveal", count: 0
    assert_empty unrevealed.map(&:to_s), "an element would stay transparent"
  end

  test "a supplier's page shows its map the same way" do
    get supplier_path(@supplier)

    assert_select ".sg-map[data-controller=map]"
    assert_select ".card:has(.sg-map).sg-reveal", count: 0
    assert_empty unrevealed.map(&:to_s)
  end

  test "the comparison page shows its map the same way" do
    get item_group_comparison_path(@group)

    assert_select ".sg-map[data-controller=map]"
    assert_select ".card:has(.sg-map).sg-reveal", count: 0
    assert_empty unrevealed.map(&:to_s)
  end

  test "the other pages that fade things in always have a controller to do it" do
    get projects_path
    assert_empty unrevealed.map(&:to_s), "projects"

    sign_in_as @approver
    get approvals_path
    assert_empty unrevealed.map(&:to_s), "approvals"

    delete destroy_user_session_path
    get root_path
    assert_empty unrevealed.map(&:to_s), "home"
  end

  test "without a token there is no map card at all, as documented" do
    ENV.delete("MAPBOX_ACCESS_TOKEN")

    get suppliers_path

    assert_select ".sg-map", count: 0
  end
end