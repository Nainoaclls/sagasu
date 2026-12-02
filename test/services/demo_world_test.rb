require "test_helper"

# The made-up demo set: 48 suppliers in four regions, marked demo, added once and removable.
class DemoWorldTest < ActiveSupport::TestCase
  test "the set is 48 suppliers, twelve in each region, and each one is valid" do
    entries = DemoWorld.entries

    assert_equal 48, entries.size
    entries.group_by { |entry| Country.find(entry[:country]).region }.each do |region, group|
      assert_equal 12, group.size, region
    end
    assert_equal entries.size, entries.map { |entry| entry[:name] }.uniq.size
  end

  test "loading adds the suppliers marked as demo, with coordinates and example addresses" do
    result = DemoWorld.load!

    assert_equal 48, result.created
    assert_equal 48, Supplier.demo.count
    supplier = Supplier.demo.find_by!(name: "Iberia Ladrillos Hermanos")
    assert_equal "Spain", supplier.country
    assert_equal "ES", Country.named(supplier.country).code
    assert_predicate supplier.latitude, :present?
    assert_match(/\.example\z/, URI(supplier.website).host)
    assert_match(/@.*\.example\z/, supplier.email)
    assert Supplier.demo.with_coordinates.count == 48
  end

  test "loading twice changes nothing" do
    DemoWorld.load!
    again = DemoWorld.load!

    assert_equal 0, again.created
    assert_equal 48, again.existing
    assert_equal 48, Supplier.count
  end

  test "a real supplier with the same name is never overwritten or marked" do
    real = create_supplier(name: "Hanbit Cement")

    result = DemoWorld.load!

    assert_equal 47, result.created
    assert_not real.reload.demo?
  end

  test "removing deletes the demo suppliers and only those" do
    real = create_supplier(name: "Real Bricks")
    DemoWorld.load!

    result = DemoWorld.remove!

    assert_equal 48, result.removed
    assert_equal 0, result.kept
    assert_equal [real], Supplier.all.to_a
  end

  test "a demo supplier on a project is kept" do
    DemoWorld.load!
    buyer = create_user
    project = create_project(user: buyer)
    group = project.item_groups.create!(title: "Bricks")
    group.group_suppliers.create!(supplier: Supplier.demo.first, selected: true)

    result = DemoWorld.remove!

    assert_equal 1, result.kept
    assert_equal 47, result.removed
    assert_equal 1, Supplier.count
  end
end
