require "test_helper"

# Offline matching: a supplier that delivers to the project area comes first, even against a better-reviewed one
# abroad that does not.
class LocalMatcherAreaTest < ActiveSupport::TestCase
  test "a supplier delivering to the area beats a better-scored one that does not" do
    buyer = create_user
    project = create_project(user: buyer, client_area: "Saitama")
    local = create_supplier(name: "Local Bricks", prefecture: "Saitama", delivery_areas: ["Saitama"],
                            monthly_capacity: nil, lead_time_days: nil, certifications: [])
    abroad = create_supplier(name: "Abroad Bricks", country: "Spain", city: "Valencia", prefecture: "Valencia",
                             delivery_areas: ["Spain"], monthly_capacity: 90_000, lead_time_days: 5,
                             certifications: ["EN 771-1"])
    3.times { Review.create!(user: buyer, supplier: abroad, rating: 5, comment: "Great", status: "verified") }
    context = Ai::SupplierContext.new(project: project, candidates: [local, abroad])
    facts = Ai::SupplierFacts.new(area: "Saitama", context: context, projects: Project.all)

    picks = Ai::LocalSupplierMatcher.new(category: "masonry", area: "Saitama", context: context, facts: facts)
                                    .suggestions([abroad, local], limit: 2)

    assert_equal [local.id, abroad.id], picks.map { |pick| pick["supplier_id"] }
  end

  test "when neither delivers there, a supplier in the same country comes before one abroad" do
    buyer = create_user
    project = create_project(user: buyer, client_area: "Saitama")
    tokyo = create_supplier(name: "Tokyo Tiles", category: "finishes", prefecture: "Tokyo", delivery_areas: ["Tokyo"],
                            monthly_capacity: nil, lead_time_days: nil, certifications: [])
    athens = create_supplier(name: "Athens Tiles", category: "finishes", country: "Greece", city: "Athens",
                             prefecture: "Attica", delivery_areas: ["Greece"], monthly_capacity: 50_000,
                             lead_time_days: 5, certifications: ["CE"])
    3.times { Review.create!(user: buyer, supplier: athens, rating: 5, comment: "Great", status: "verified") }
    context = Ai::SupplierContext.new(project: project, candidates: [tokyo, athens])
    facts = Ai::SupplierFacts.new(area: "Saitama", context: context, projects: Project.all)

    picks = Ai::LocalSupplierMatcher.new(category: "finishes", area: "Saitama", context: context, facts: facts)
                                    .suggestions([athens, tokyo], limit: 2)

    assert_equal [tokyo.id, athens.id], picks.map { |pick| pick["supplier_id"] }
  end
end
