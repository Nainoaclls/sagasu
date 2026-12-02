require "test_helper"

# The made-up demo set: 120 suppliers in four regions, marked demo, added once and removable.
class DemoWorldTest < ActiveSupport::TestCase
  test "the set is 120 suppliers, thirty in each region, and each one is valid" do
    entries = DemoWorld.entries

    assert_equal 120, entries.size
    entries.group_by { |entry| Country.find(entry[:country]).region }.each do |region, group|
      assert_equal 30, group.size, region
    end
    assert_equal entries.size, entries.map { |entry| entry[:name] }.uniq.size
  end

  test "loading adds the suppliers marked as demo, with coordinates and example addresses" do
    result = DemoWorld.load!

    assert_equal DemoWorld.entries.size, result.created
    assert_equal DemoWorld.entries.size, Supplier.demo.count
    supplier = Supplier.demo.find_by!(name: "Iberia Ladrillos Hermanos")
    assert_equal "Spain", supplier.country
    assert_equal "ES", Country.named(supplier.country).code
    assert_predicate supplier.latitude, :present?
    assert_match(/\.example\z/, URI(supplier.website).host)
    assert_match(/@.*\.example\z/, supplier.email)
    assert Supplier.demo.with_coordinates.count == DemoWorld.entries.size
  end

  test "loading twice changes nothing" do
    DemoWorld.load!
    again = DemoWorld.load!

    assert_equal 0, again.created
    assert_equal DemoWorld.entries.size, again.existing
    assert_equal DemoWorld.entries.size, Supplier.count
  end

  test "each demo supplier gets three to five made-up reviews, marked demo and out of the AI's reach" do
    result = DemoWorld.load!

    assert_equal Review.demo.count, result.reviews
    Supplier.demo.each { |supplier| assert_includes 3..5, supplier.reviews.count, supplier.name }
    assert(Review.demo.all? { |review| review.demo? && !review.ai_usable? && review.visible_to_organization? })
    assert_includes Review.demo.pluck(:status), "verified"
    assert Review.demo.any? { |review| review.criteria.any? }
    assert_equal DemoWorld::REVIEWERS, DemoWorld.reviewers.count
    assert(DemoWorld.reviewers.all? { |user| user.email.end_with?("@demo.sagasu.invalid") })
  end

  test "the reviews are the same every time for a supplier, and loading again adds none" do
    DemoWorld.load!
    first = Review.demo.order(:id).pluck(:supplier_id, :rating, :comment)

    assert_equal 0, DemoWorld.load!.reviews
    assert_equal first, Review.demo.order(:id).pluck(:supplier_id, :rating, :comment)
  end

  test "a demo supplier loaded before reviews existed gets them on the next load" do
    DemoWorld.load!
    Review.demo.delete_all

    assert_equal DemoWorld.entries.size, Supplier.demo.count
    assert_operator DemoWorld.load!.reviews, :>, 0
  end

  test "a real supplier with the same name is never overwritten or marked" do
    real = create_supplier(name: "Hanbit Cement")

    result = DemoWorld.load!

    assert_equal DemoWorld.entries.size - 1, result.created
    assert_not real.reload.demo?
  end

  test "removing deletes the demo suppliers and only those" do
    real = create_supplier(name: "Real Bricks")
    DemoWorld.load!

    result = DemoWorld.remove!

    assert_equal DemoWorld.entries.size, result.removed
    assert_equal 0, result.kept
    assert_equal [real], Supplier.all.to_a
    assert_equal 0, Review.count
    assert_equal 0, DemoWorld.reviewers.count
  end

  test "a real review on a demo supplier is never removed with the set" do
    DemoWorld.load!
    buyer = create_user
    supplier = Supplier.demo.first
    real = Review.create!(user: buyer, supplier: supplier, rating: 3, comment: "Our own")
    project = create_project(user: buyer)
    project.item_groups.create!(title: "Bricks").group_suppliers.create!(supplier: supplier, selected: true)

    DemoWorld.remove!

    assert_equal [real], Review.where(supplier: supplier).where(demo: false).to_a
    assert_equal 1, Supplier.count
  end

  test "a demo supplier someone really reviewed is kept too, even off any project" do
    DemoWorld.load!
    supplier = Supplier.demo.first
    real = Review.create!(user: create_user, supplier: supplier, rating: 5, comment: "Our own")

    result = DemoWorld.remove!

    assert_equal 1, result.kept
    assert_equal DemoWorld.entries.size - 1, result.removed
    assert_includes supplier.reload.reviews, real
  end

  test "a demo supplier on a project is kept" do
    DemoWorld.load!
    buyer = create_user
    project = create_project(user: buyer)
    group = project.item_groups.create!(title: "Bricks")
    group.group_suppliers.create!(supplier: Supplier.demo.first, selected: true)

    result = DemoWorld.remove!

    assert_equal 1, result.kept
    assert_equal DemoWorld.entries.size - 1, result.removed
    assert_equal 1, Supplier.count
  end
end
