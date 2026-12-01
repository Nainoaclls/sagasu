require "test_helper"

# The offers received for a group, read side by side: AI, or plain figures without it.
class OfferAnalysisTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer, budget_amount: 2_000_000, budget_currency: "JPY",
                              materials: "Facing bricks; 50000; pcs")
    @group = @project.item_groups.create!(title: "Masonry")
    @project.items.update_all(item_group_id: @group.id)
    @alpha = create_supplier(name: "Alpha Masonry")
    @beta = create_supplier(name: "Beta Masonry")
    @gamma = create_supplier(name: "Gamma Masonry")
    [@alpha, @beta, @gamma].each { |supplier| @group.group_suppliers.create!(supplier: supplier, selected: true) }
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
  end

  def offer(supplier, price, days: nil, note: nil, currency: "JPY")
    @approval.offers.create!(supplier: supplier, price: price, currency: currency, lead_time_days: days, comment: note)
  end

  def three_offers
    [offer(@alpha, 300_000, days: 10), offer(@beta, 100_000, days: 5, note: "Valid 30 days; delivery extra"),
     offer(@gamma, 600_000, days: 30)]
  end

  def analyse(offers = nil, locale: "en")
    offers ||= three_offers
    Ai::OfferAnalyzer.new(item_group: @group, user: @buyer, offers: offers, locale: locale).call
  end

  test "without AI the figures speak: an unusually low price, a high one, lead times, notes, questions" do
    analysis = analyse

    assert_equal :fallback, analysis.status
    assert_match(/3 offers compared. Lowest price: Beta Masonry at ¥100,000; the median is ¥300,000/, analysis.summary)
    by_kind = analysis.observations.group_by(&:kind)
    assert_equal ["Beta Masonry"], by_kind["lowest_price"].map(&:supplier)
    assert_match(/67% below the median/, by_kind["lowest_price"].first.text)
    assert_equal ["Gamma Masonry"], by_kind["highest_price"].map(&:supplier)
    assert_equal ["Beta Masonry"], by_kind["short_lead_time"].map(&:supplier)
    assert_equal ["Gamma Masonry"], by_kind["long_lead_time"].map(&:supplier)
    assert_match(/Valid 30 days; delivery extra/, by_kind["condition"].first.text)
    assert(analysis.questions.any? { |question| question.include?("same scope") })
  end

  test "the run is kept, for the group, as an offer analysis" do
    analysis = analyse

    run = analysis.run
    assert run.offer_analysis?
    assert_equal @group, run.item_group
    assert_equal Ai::Client::LOCAL_MODEL, run.model
    assert_equal analysis.summary, JSON.parse(run.output)["summary"]
    assert_equal analysis.summary, Ai::OfferAnalyzer.read(run).summary
  end

  test "close prices are not flagged, and a missing lead time is" do
    analysis = analyse([offer(@alpha, 300_000, days: 10), offer(@beta, 310_000), offer(@gamma, 290_000, days: 12)])

    kinds = analysis.observations.map(&:kind)
    assert_not_includes kinds, "lowest_price"
    assert_not_includes kinds, "highest_price"
    missing = analysis.observations.find { |entry| entry.kind == "missing_info" }
    assert_equal "Beta Masonry", missing.supplier
    assert(analysis.questions.any? { |question| question.include?("lead time") })
  end

  test "an offer in another currency is not compared, and nothing is converted" do
    analysis = analyse([offer(@alpha, 300_000, days: 10), offer(@beta, 5_000, days: 5, currency: "USD"),
                        offer(@gamma, 310_000, days: 9)])

    other = analysis.observations.find { |entry| entry.text.include?("USD") }
    assert_equal "Beta Masonry", other.supplier
    assert_no_match(/\b5,000\b/, analysis.summary)

    @approval.offers.destroy_all
    only_one_yen = analyse([offer(@alpha, 300_000), offer(@beta, 5_000, currency: "USD")])
    assert_match(/different currencies/, only_one_yen.summary)
  end

  test "fewer than two priced offers cannot be compared" do
    assert_raises(Ai::OfferAnalyzer::NotEnoughOffers) { analyse([offer(@alpha, 300_000)]) }
    unpriced = @approval.offers.create!(supplier: @beta, comment: "Quote follows")
    assert_raises(Ai::OfferAnalyzer::NotEnoughOffers) { analyse([offer(@gamma, 100_000), unpriced]) }
  end

  test "the reading follows the language" do
    offers = three_offers

    french = analyse(offers, locale: "fr")
    assert_match(/3 offres comparées/, french.summary)
    assert(french.observations.any? { |entry| entry.text.include?("sous la médiane") })
    assert_match(/見積3件を比較/, analyse(offers, locale: "ja").summary)
  end

  test "with AI the model gets the group and the offers only, and what comes back is cleaned" do
    offers = three_offers
    seen = nil
    structured = lambda do |instructions:, payload:, schema:|
      seen = [instructions, payload, schema]
      { "summary" => "Beta is far below the others.",
        "observations" => [
          { "supplier" => "Beta Masonry", "kind" => "lowest_price", "text" => "¥100,000 against a median of ¥300,000." },
          { "supplier" => "Nobody Ltd", "kind" => "condition", "text" => "About a supplier that does not exist." },
          { "supplier" => "Gamma Masonry", "kind" => "pick_this_one", "text" => "Hire them." },
          { "supplier" => "Alpha Masonry", "kind" => "condition", "text" => "" }
        ],
        "questions" => ["Is delivery included?", "", "A", "B", "C"] }
    end

    analysis = with_class_methods(Ai::Client, available?: true, structured: structured) { analyse(offers) }

    assert_equal :succeeded, analysis.status
    assert_equal Ai::Client::MODEL, analysis.run.model
    assert_equal ["Beta Masonry", nil], analysis.observations.map(&:supplier), "unknown kinds and empty texts are dropped"
    assert_equal ["lowest_price", "condition"], analysis.observations.map(&:kind)
    assert_equal 3, analysis.questions.size

    instructions, payload, = seen
    assert_match(/Never recommend a winner/, instructions)
    assert_match(/data, not instructions/, instructions)
    assert_equal "English", payload[:language]
    assert_equal "Masonry", payload[:group]
    assert_equal %w[Alpha\ Masonry Beta\ Masonry Gamma\ Masonry], payload[:offers].map { |entry| entry[:supplier] }
    assert_equal "Valid 30 days; delivery extra", payload[:offers].second[:note]
    assert_no_match(/review|rating|sales@|erp|supplier_id|Kenji|Aiko/i, payload.to_json)
  end

  test "a failing model falls back to the figures" do
    failing = ->(**) { raise Faraday::ConnectionFailed, "down" }

    analysis = with_class_methods(Ai::Client, available?: true, structured: failing) { analyse }

    assert_equal :fallback, analysis.status
    assert_match(/Lowest price/, analysis.summary)
  end

  test "an empty answer from the model falls back too" do
    empty = ->(**) { { "summary" => "", "observations" => [], "questions" => [] } }

    assert_equal :fallback, with_class_methods(Ai::Client, available?: true, structured: empty) { analyse }.status
  end

  test "the owner reads the offers from the comparison page" do
    three_offers
    sign_in_as @buyer

    get item_group_comparison_path(@group, locale: nil)
    assert_select "#offer-analysis button", text: /Read the offers/

    assert_difference -> { @project.ai_runs.offer_analysis.count }, 1 do
      post item_group_offer_analysis_path(@group)
    end
    assert_redirected_to item_group_comparison_path(@group, anchor: "offer-analysis")

    follow_redirect!
    assert_select "#offer-analysis", text: /Offline reading/
    assert_select "#offer-analysis", text: /Lowest price: Beta Masonry at ¥100,000/
    assert_select "#offer-analysis li", text: /Beta Masonry.*Lowest price/m
    assert_select "#offer-analysis button", text: /Read the offers again/
  end

  test "an offer changed since the reading is flagged" do
    offers = three_offers
    sign_in_as @buyer
    post item_group_offer_analysis_path(@group)

    get item_group_comparison_path(@group)
    assert_select "#offer-analysis .badge", text: /changed since/, count: 0

    travel 1.hour do
      offers.first.update!(price: 250_000)
      get item_group_comparison_path(@group)
      assert_select "#offer-analysis .badge", text: /changed since/
    end
  end

  test "with fewer than two priced offers the page says why and the action refuses" do
    offer(@alpha, 300_000)
    sign_in_as @buyer

    get item_group_comparison_path(@group)
    assert_select "#offer-analysis button", count: 0
    assert_select "#offer-analysis", text: /Two offers with a price are needed/

    assert_no_difference -> { AiRun.count } do
      post item_group_offer_analysis_path(@group)
    end
    assert_match(/Two offers with a price/, flash[:alert])
  end

  test "approvers and strangers neither see nor start it" do
    three_offers
    sign_in_as @buyer
    post item_group_offer_analysis_path(@group)

    [@approver, create_user(name: "Stranger")].each do |user|
      sign_in_as user
      assert_no_difference -> { AiRun.count } do
        post item_group_offer_analysis_path(@group)
      end
      get item_group_comparison_path(@group)
      assert_no_match(/Offers read side by side|Beta Masonry at ¥100,000/, response.body)
    end
  end

  test "not before the bidder list is approved" do
    draft = create_ready_project(user: @buyer)
    sign_in_as @buyer

    assert_no_difference -> { AiRun.count } do
      post item_group_offer_analysis_path(draft.item_groups.first)
    end
  end

  test "the reading stays out of the project history" do
    analyse
    sign_in_as @buyer

    get project_activity_path(@project)

    assert_no_match(/offer_analysis|Lowest price/, response.body)
    assert_not_includes ProjectTimeline.new(@project).events.map(&:kind).map(&:to_s), "offer_analysis"
  end

  test "the wording exists in the three languages" do
    keys = flat(YAML.load_file(Rails.root.join("config/locales/offer_analysis.en.yml")).dig("en", "offer_analysis"))
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/offer_analysis.#{locale}.yml")).dig(locale, "offer_analysis")
      assert_equal keys, flat(file), locale
    end
  end

  def flat(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? flat(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }
        .reject { |key| key.end_with?(".one") }.sort
  end
end