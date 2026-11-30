require "test_helper"

# The end of the journey: the awarded contract against the budget, and placing the order.
class CloseOrderTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.update!(budget_amount: 1_000_000, budget_currency: "JPY")
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    @supplier = @project.selected_group_suppliers.first.supplier
    sign_in_as @buyer
  end

  def award(price: 250_000, currency: "JPY", lead_time_days: 9)
    offer = @approval.offers.create!(supplier: @supplier, price: price, currency: currency,
                                     lead_time_days: lead_time_days)
    offer.award!
    offer
  end

  def panel
    get approval_rfq_invitations_path(@approval)
    css_select("section[aria-labelledby=order-title]")
  end

  test "before any award the panel says what to do" do
    get approval_rfq_invitations_path(@approval)

    assert_select "#order-title"
    assert_select "section", text: /No contract awarded yet/
    assert_select "form[action=?]", place_order_project_path(@project), 0
  end

  test "the gauge shows the contract against the budget, with what is left" do
    award(price: 250_000)

    get approval_rfq_invitations_path(@approval)

    assert_select "section", text: /Contract awarded to #{Regexp.escape(@supplier.name)} at ¥250,000/
    assert_select "[role=progressbar][aria-valuenow='25']"
    assert_select ".progress-bar.bg-success"
    assert_select "section", text: /¥250,000 of the ¥1,000,000 budget.*\(25%\).*¥750,000 left/m
  end

  test "close to the budget it warns, over it it says by how much" do
    award(price: 900_000)
    get approval_rfq_invitations_path(@approval)
    assert_select ".progress-bar.bg-warning"

    @approval.offers.first.update!(price: 1_200_000)
    get approval_rfq_invitations_path(@approval)
    assert_select ".progress-bar.bg-danger"
    assert_select "[role=progressbar][aria-valuenow='100']", 1, "the bar stops at full"
    assert_select "section", text: /¥200,000 over the budget/
  end

  test "no budget, or another currency, means no gauge and no guessed exchange rate" do
    award(price: 5_000, currency: "USD")
    get approval_rfq_invitations_path(@approval)
    assert_select "[role=progressbar]", 0
    assert_select "section", text: /not in JPY.*not compared/

    @project.update!(budget_amount: nil)
    get approval_rfq_invitations_path(@approval)
    assert_select "section", text: /No budget is set/
  end

  test "ProjectBudget numbers" do
    budget = ProjectBudget.new(@project)
    assert_not budget.comparable?
    assert_nil budget.share

    award(price: 250_000, currency: nil) # a blank currency is the project's
    budget = ProjectBudget.new(@project.reload)
    assert budget.comparable?
    assert_equal 0.25, budget.share
    assert_equal 750_000, budget.remaining
    assert_equal :success, budget.tone
    assert_not budget.over?
  end

  test "placing the order marks the project done, with a badge and an event, and the To do goes quiet" do
    award
    get projects_path
    assert_select ".sg-todo-item", text: /Invite the suppliers/

    assert_changes -> { @project.reload.closed? }, from: false, to: true do
      patch place_order_project_path(@project)
    end

    follow_redirect!
    assert_match(/Order marked as placed/, flash[:notice].to_s + response.body)
    get project_path(@project)
    assert_select ".sg-project-head .badge", text: /Order placed/
    get projects_path
    assert_select ".sg-todo-item", text: /Invite the suppliers/, count: 0
    get project_activity_path(@project)
    assert_select ".sg-activity-item", text: /Aiko Buyer placed the order with #{Regexp.escape(@supplier.name)}/
  end

  test "the panel then shows the date and lets the buyer reopen" do
    award
    patch place_order_project_path(@project)

    get approval_rfq_invitations_path(@approval)
    assert_select "section", text: /Order placed on/
    assert_select "form[action=?]", place_order_project_path(@project), 0
    assert_select "form[action=?]", reopen_order_project_path(@project)

    patch reopen_order_project_path(@project)
    assert_not @project.reload.closed?
  end

  test "no order without an award, and not twice" do
    patch place_order_project_path(@project)
    assert_not @project.reload.closed?, "the policy refuses before any award"
    error = assert_raises(ActiveRecord::RecordInvalid) { @project.place_order! }
    assert_match(/once the contract is awarded/, error.message)

    award
    patch place_order_project_path(@project)
    first_date = @project.reload.closed_at
    patch place_order_project_path(@project)
    assert_equal first_date, @project.reload.closed_at
  end

  test "only the buyer who owns the project" do
    award
    sign_in_as @approver
    patch place_order_project_path(@project)
    assert_not @project.reload.closed?

    sign_in_as create_user(name: "Stranger")
    patch place_order_project_path(@project)
    assert_not @project.reload.closed?

    sign_in_as @buyer
    patch place_order_project_path(@project)
    sign_in_as @approver
    patch reopen_order_project_path(@project)
    assert @project.reload.closed?
  end

  test "a project that is not approved cannot be ordered" do
    draft = create_ready_project(user: @buyer)

    patch place_order_project_path(draft)

    assert_not draft.reload.closed?
  end

  test "the panel is translated" do
    award

    get locale_path("fr")
    get approval_rfq_invitations_path(@approval)
    assert_select "#order-title", text: /Commande et budget/
    assert_select "button", text: /Marquer la commande comme passée/

    get locale_path("ja")
    get approval_rfq_invitations_path(@approval)
    assert_select "#order-title", text: /発注と予算/
  end
end
