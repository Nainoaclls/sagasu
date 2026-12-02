require "test_helper"

# Supplier suggestions cite facts by id instead of writing evidence: only the supplier's own real facts reach the
# buyer, whatever the model answers, and the offline matcher cites the same facts.
class AiCitedEvidenceTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user
    @project = create_project(user: @buyer, client_area: "Tokyo")
    @group = @project.item_groups.create!(title: "Bricks")
    @project.items.update_all(item_group_id: @group.id)
    @good = create_supplier(name: "Good Bricks", delivery_areas: ["Tokyo"], monthly_capacity: 50_000,
                            capacity_unit: "bricks", lead_time_days: 7, certifications: ["JIS A 5210"])
    @other = create_supplier(name: "Other Bricks", prefecture: "Osaka", city: "Sakai", delivery_areas: ["Osaka"],
                             monthly_capacity: nil,
                             lead_time_days: nil, certifications: [])
  end

  def facts
    Ai::SupplierFacts.new(area: "Tokyo", context: Ai::SupplierContext.new(project: @project, candidates: [@good, @other]),
                          projects: Pundit.policy_scope!(@buyer, Project))
  end

  def with_model_answer(answer, &)
    captured = {}
    structured = lambda do |instructions:, payload:, schema:|
      captured[:payload] = payload
      captured[:schema] = schema
      answer.respond_to?(:call) ? answer.call(payload) : answer
    end
    with_class_methods(Ai::Client, available?: true, structured: structured, &)
    captured
  end

  test "each candidate's facts come from its record, with ids of its own" do
    list = facts.for(@good)

    assert_includes list.map(&:text), "Delivers to Tokyo"
    assert_includes list.map(&:text), "Capacity: 50,000 bricks / month"
    assert(list.all? { |fact| fact.id.start_with?("s#{@good.id}-") })
    assert_not(facts.for(@other).map(&:text).any? { |text| text.start_with?("Delivers to") })
  end

  test "only the supplier's own cited facts are kept: invented ids and another supplier's ids are dropped" do
    resolver = facts
    good_capacity = resolver.for(@good).find { |fact| fact.id.end_with?("-capacity") }.id
    other_location = resolver.for(@other).find { |fact| fact.id.end_with?("-location") }.id

    texts = resolver.resolve(@good, [good_capacity, other_location, "made-up", good_capacity])

    assert_equal ["Capacity: 50,000 bricks / month"], texts
  end

  test "with the AI, the payload carries the facts, the schema only allows their ids, and evidence is resolved" do
    answer = lambda do |payload|
      good = payload[:candidates].find { |candidate| candidate[:supplier_id] == @good.id }
      other = payload[:candidates].find { |candidate| candidate[:supplier_id] == @other.id }
      { "suggestions" => [{ "supplier_id" => @good.id, "reason" => "Fits the need.",
                            "evidence_ids" => [good[:facts].first[:id], other[:facts].first[:id], "invented-1"],
                            "missing_info" => [] }] }
    end

    captured = nil
    run = nil
    captured = with_model_answer(answer) { run = Ai::SupplierRecommender.new(item_group: @group, user: @buyer).call }

    assert_equal "succeeded", run.status
    fact_enum = captured[:schema].dig(:properties, :suggestions, :items, :properties, :evidence_ids, :items, :enum)
    assert_includes fact_enum, facts.for(@good).first.id
    link = @group.group_suppliers.find_by!(supplier: @good)
    assert_equal [facts.for(@good).first.text], link.evidence
  end

  test "offline, the matcher cites the same facts" do
    run = Ai::SupplierRecommender.new(item_group: @group, user: @buyer).call

    assert_equal "fallback", run.status
    link = @group.group_suppliers.find_by!(supplier: @good)
    assert_includes link.evidence, "Delivers to Tokyo"
    assert(link.evidence.all? { |text| facts.for(@good).map(&:text).include?(text) })
  end

  test "the track record facts count only what the buyer may open, and never carry a price" do
    texts = facts.for(@good).map(&:text)

    assert(texts.none? { |text| text.match?(/¥|\$|€|price/i) })
  end
end
