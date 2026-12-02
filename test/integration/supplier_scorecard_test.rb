require "test_helper"

# The supplier's track record: invited, answered (and how fast), declined, won. Only over the projects the reader
# may open, and only counts.
class SupplierScorecardTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @other = create_user(name: "Yuki Buyer")
    @approver = create_user(role: "approver")
    @supplier = create_supplier(name: "Alpha Masonry")
  end

  # An approved list with the supplier on it, invited `days_ago`, answering after `reply_after` days (nil = no offer)
  def invited!(owner:, days_ago: 10, reply_after: nil, price: 100_000, award: false, declined: false)
    project = create_project(user: owner)
    group = project.item_groups.create!(title: "Masonry")
    project.items.update_all(item_group_id: group.id)
    group.group_suppliers.create!(supplier: @supplier, selected: true)
    project.reload.submit_for_approval!(approver: @approver)
    approval = project.latest_approval
    approval.decide!(decision: :approved)
    sent = days_ago.days.ago
    approval.rfq_invitations.create!(supplier: @supplier, sent_at: sent, declined_at: (Time.current if declined))
    if reply_after
      offer = approval.offers.create!(supplier: @supplier, price: price, currency: "JPY",
                                      submitted_at: sent + reply_after.days)
      offer.award! if award
    end
    project
  end

  def scorecard_for(user)
    SupplierScorecard.new(@supplier, projects: Pundit.policy_scope!(user, Project))
  end

  test "counts the invitations, the answers with their median delay, the declines and the wins" do
    invited!(owner: @buyer, reply_after: 2, award: true)
    invited!(owner: @buyer, reply_after: 4)
    invited!(owner: @buyer, declined: true)
    invited!(owner: @buyer)

    card = scorecard_for(@buyer)

    assert_equal 4, card.invited
    assert_equal 2, card.answered
    assert_equal 50, card.answer_rate
    assert_equal 1, card.declined
    assert_equal 3.0, card.reply_days
    assert_equal 2, card.quoted
    assert_equal 1, card.won
  end

  test "only the projects the reader may open count" do
    invited!(owner: @buyer, reply_after: 1)
    invited!(owner: @other, reply_after: 5, award: true)

    assert_equal 1, scorecard_for(@buyer).invited
    assert_equal 0, scorecard_for(@buyer).won
    assert_equal 1, scorecard_for(@other).won
  end

  test "an invitation that never went out is not counted, and an empty record says so" do
    assert_not scorecard_for(@buyer).any?
    assert_nil scorecard_for(@buyer).answer_rate
    assert_nil scorecard_for(@buyer).reply_days

    sign_in_as @buyer
    get supplier_path(@supplier)
    assert_select "#scorecard", text: /not been invited/
  end

  test "the supplier page shows the record, with no project name or price" do
    project = invited!(owner: @buyer, reply_after: 2, award: true, price: 123_456)
    sign_in_as @buyer

    get supplier_path(@supplier)

    assert_select "#scorecard h2", text: /Track record/
    assert_select "#scorecard", text: /1 time \(100%\)/
    assert_select "#scorecard", text: %r{2 days \(median\)}
    assert_select "#scorecard", text: /1 of 1 priced offer/
    assert_select "#scorecard", text: /#{Regexp.escape(project.title)}/, count: 0
    assert_select "#scorecard", text: /123/, count: 0
  end

  test "a review that fails to save still shows the page with the record" do
    sign_in_as @buyer

    post supplier_reviews_path(@supplier), params: { review: { rating: 4, comment: "", visibility: "organization" } }

    assert_response :unprocessable_entity
    assert_select "#scorecard"
  end

  test "the record is in every language" do
    invited!(owner: @buyer, reply_after: 2)
    sign_in_as @buyer

    { "fr" => "Historique", "ja" => "取引実績", "es" => "Historial" }.each do |locale, title|
      get locale_path(locale)
      get supplier_path(@supplier)
      assert_select "#scorecard h2", text: /#{title}/
    end
  end
end
