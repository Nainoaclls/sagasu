require "test_helper"

# More reviews, and better ones: rated criterion by criterion, asked for once an order is placed, and made-up demo
# reviews that are marked as such and never read by the AI.
class ReviewCollectionTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @supplier = create_supplier(name: "Alpha Masonry")
  end

  def review!(user: @buyer, rating: 4, status: "verified", **attributes)
    Review.create!({ user: user, supplier: @supplier, rating: rating, comment: "Fine work", status: status }
                     .merge(attributes))
  end

  test "criteria keep only real ratings from 1 to 5" do
    review = review!(criteria: { "quality" => "5", "delivery" => "", "price" => "9", "speed" => "3",
                                 "communication" => " 2 " })

    assert_equal({ "quality" => 5, "communication" => 2 }, review.reload.criteria)
    assert_equal 5, review.criterion(:quality)
    assert_nil review.criterion("delivery")
  end

  test "a review without criteria is still a review" do
    assert_equal({}, review!.criteria)
  end

  test "the form offers each criterion and a review is saved with them" do
    sign_in_as @buyer
    get supplier_path(@supplier)

    assert_select "select[name^='review[criteria]']", Review::CRITERIA.size

    assert_difference -> { Review.count }, 1 do
      post supplier_reviews_path(@supplier), params: { review: {
        rating: 4, comment: "Good", visibility: "organization", ai_usable: "1",
        criteria: { quality: "5", delivery: "3", communication: "", price: "4" }
      } }
    end

    assert_equal({ "quality" => 5, "delivery" => 3, "price" => 4 }, Review.last.criteria)
  end

  test "each review shows its criteria, and the page averages the verified ones" do
    review!(criteria: { "quality" => 5, "delivery" => 4 })
    review!(criteria: { "quality" => 3 })
    review!(status: "unverified", criteria: { "quality" => 1 })
    sign_in_as @buyer

    get supplier_path(@supplier)

    assert_select ".sg-review-criteria li", text: /Quality ★5/
    assert_select ".sg-criteria li", text: /Quality 4\.0\/5/
    assert_select ".sg-criteria li", text: /Delivery 4\.0\/5/
    assert_select ".sg-criteria li", text: /Price/, count: 0
  end

  test "the criteria are in each language" do
    review!(criteria: { "quality" => 5 })
    sign_in_as @buyer

    { "fr" => "Qualité", "ja" => "品質", "es" => "Calidad" }.each do |locale, word|
      get locale_path(locale)
      get supplier_path(@supplier)
      assert_select ".sg-review-criteria li", text: /#{word}/
    end
  end

  test "a demo review wears a badge, the others do not" do
    review!(demo: true, comment: "Made up")
    review!(comment: "Real one")
    sign_in_as @buyer

    get supplier_path(@supplier)

    assert_select "li.sg-review", text: /Made up/ do
      assert_select ".badge", text: /Demo review/
    end
    assert_select "li.sg-review", text: /Real one/ do
      assert_select ".badge", text: /Demo review/, count: 0
    end
  end

  test "the AI never reads a demo review" do
    project = create_project(user: @buyer)
    real = review!(ai_usable: true, comment: "Real")
    review!(ai_usable: true, demo: true, comment: "Made up")

    assert_equal [real], Review.ai_context_for(project).to_a
  end

  # ----- asked to rate after the order -----

  def placed_order
    project = create_ready_project(user: @buyer)
    project.update!(budget_amount: 1_000_000, budget_currency: "JPY")
    project.submit_for_approval!(approver: @approver)
    approval = project.latest_approval
    approval.decide!(decision: :approved)
    supplier = project.selected_group_suppliers.first.supplier
    approval.offers.create!(supplier: supplier, price: 250_000, currency: "JPY", lead_time_days: 9).award!
    [project.reload, approval, supplier]
  end

  test "placing the order asks the buyer to rate the awarded suppliers, once" do
    project, = placed_order

    assert_difference -> { @buyer.notifications.where(kind: "review_request").count }, 1 do
      project.place_order!
    end
    assert_equal 1, project.suppliers_to_review.size
  end

  test "an order with nobody awarded is not placed, so nobody is asked" do
    project = create_ready_project(user: @buyer)

    assert_raises(ActiveRecord::RecordInvalid) { project.place_order! }
    assert_empty project.suppliers_to_review
  end

  test "the order panel lists the awarded suppliers with a link to rate them for this project" do
    project, approval, supplier = placed_order
    project.place_order!
    sign_in_as @buyer

    get approval_rfq_invitations_path(approval)

    assert_select "#review-requests h3", text: /Rate your suppliers/
    assert_select "#review-requests a[href=?]", supplier_path(supplier, project_id: project.id, anchor: "review-form-title"),
                  text: /Rate/
  end

  test "once rated, the supplier is marked as rated and the request is over" do
    project, approval, supplier = placed_order
    project.place_order!
    review!(supplier: supplier, comment: "Delivered well")
    sign_in_as @buyer

    get approval_rfq_invitations_path(approval)

    assert_select "#review-requests .badge", text: /Rated/
    assert_empty project.suppliers_to_review
  end

  test "before the order is placed the panel does not ask for reviews" do
    _, approval, = placed_order
    sign_in_as @buyer

    get approval_rfq_invitations_path(approval)

    assert_select "#review-requests", count: 0
  end

  test "coming from the request, the review form is for that project and says so" do
    project, _, supplier = placed_order
    sign_in_as @buyer

    get supplier_path(supplier, project_id: project.id)

    assert_select "input#review_visibility_project[checked]"
    assert_select "select[name='review[project_id]'] option[selected][value=?]", project.id.to_s
    assert_select "p", text: /rating this supplier for “#{Regexp.escape(project.title)}”/

    get supplier_path(supplier, project_id: 0)
    assert_select "input#review_visibility_organization[checked]"
  end

  test "the bell opens the order panel for a review request" do
    project, approval, = placed_order
    project.place_order!
    sign_in_as @buyer
    notification = @buyer.notifications.find_by!(kind: "review_request")

    get notification_path(notification)

    assert_redirected_to approval_rfq_invitations_path(approval)
    get notifications_path
    assert_response :success
  end

  test "the request and the reminder are in every language" do
    I18n.available_locales.each do |locale|
      %w[review_request review_reminder].each do |kind|
        assert I18n.exists?("notifications.messages.#{kind}", locale), "#{kind} in #{locale}"
      end
      assert I18n.exists?("review_requests.title", locale)
    end
  end
end
