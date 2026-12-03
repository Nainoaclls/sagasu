require "test_helper"

# The demo seeds: they run on a database that already holds data (approval steps, invitations, offers… used to
# stop the cleanup), twice in a row, and leave every part of the journey to show.
class DemoSeedsTest < ActiveSupport::TestCase
  def seed
    capture_io { Rails.application.load_seed }
  end

  test "the seeds run twice in a row, the second time on a full database" do
    seed
    first = [User.count, Supplier.count, Project.count, Review.count]
    seed

    assert_equal first, [User.count, Supplier.count, Project.count, Review.count]
    assert_equal 1, User.where(email: "aiko@sagasu.test").count
  end

  test "the demo shows every step of the journey" do
    seed

    assert_equal 48 + DemoWorld.entries.size, Supplier.count
    assert_equal DemoWorld.entries.size, Supplier.demo.count

    warehouse = Project.find_by!(title: "Yokohama logistics warehouse")
    assert warehouse.pending_approval?
    assert warehouse.latest_approval.sequential?
    assert warehouse.project_messages.any?
    assert ApprovalCircuit.exists?(name: "Site then board")

    school = Project.find_by!(title: "Saitama elementary school renovation")
    assert school.closed?, "the order is placed"
    assert_operator school.awarded_offers.count, :>=, 1
    assert school.latest_approval.offers.exists?(source: "supplier"), "an answer came from the supplier's link"
    assert school.latest_approval.rfq_invitations.where.not(declined_at: nil).exists?
    assert SupplierQuestion.where(shared: true).where.not(answer: nil).exists?
    assert Notification.exists?(kind: "review_request", project: school)
    assert school.suppliers_to_review.any?, "one awarded supplier is still to rate"

    valencia = Project.find_by!(title: "Valencia boutique hotel refurbishment")
    assert valencia.pending_approval?
    assert_equal "EUR", valencia.budget_currency
    assert valencia.selected_group_suppliers.joins(:supplier).merge(Supplier.demo).exists?
    assert_equal "es", User.find_by!(email: "lucia@sagasu.test").locale
    assert_equal "fr", User.find_by!(email: "camille@sagasu.test").locale

    parking = Project.find_by!(title: "Kawasaki parking deck")
    assert parking.archived?
    assert parking.closed?
    assert_operator parking.closed_at, :<, 100.days.ago

    assert Review.where.not(criteria: {}).where(demo: false).exists?
    assert_equal %i[expired expiring open valid], Homologation.all.map(&:state).uniq.sort
  end

  test "they refuse to wipe a production database unless asked" do
    source = Rails.root.join("db/seeds.rb").read

    assert_match(/Rails\.env\.production\? && ENV\["SAGASU_SEED_DEMO"\] != "1"/, source)
  end
end
