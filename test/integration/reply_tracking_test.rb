require "test_helper"

# Following the suppliers' answers up: where each one stands, the date to answer by, declining,
# reminders in the supplier's language, and the To do row for suppliers who are late.
class ReplyTrackingTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @second = create_supplier(name: "Second Mason")
    @project.item_groups.first.group_suppliers.create!(supplier: @second, selected: true)
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    @first = @project.selected_group_suppliers.where.not(supplier: @second).first.supplier
    @first.update!(country: "Japan", email: "sales@first.example")
  end

  def state_of(supplier)
    RfqTracking.new(@approval.reload).rows.find { |row| row.supplier == supplier }.state
  end

  def send_to(supplier, at: Time.current)
    # Opening the invitation page already creates the row (it holds the supplier's reply link)
    invitation = @approval.rfq_invitations.find_or_create_by!(supplier: supplier)
    invitation.update!(sent_at: at, user: @buyer)
    invitation
  end

  test "a supplier goes from not contacted to waiting to answered" do
    assert_equal :not_sent, state_of(@first)

    send_to(@first)
    assert_equal :waiting, state_of(@first)

    @approval.offers.create!(supplier: @first, price: 100)
    assert_equal :replied, state_of(@first)
  end

  test "declining beats everything else, reopening brings the supplier back" do
    invitation = send_to(@first)
    invitation.decline!(by: @buyer)
    assert_equal :declined, state_of(@first)

    @approval.offers.create!(supplier: @first, price: 100)
    assert_equal :declined, state_of(@first)

    invitation.reopen!
    assert_equal :replied, state_of(@first)
  end

  test "without a due date a supplier is late after 7 days, with one it is the date that counts" do
    send_to(@first, at: 8.days.ago)
    assert_equal :late, state_of(@first)

    @approval.update!(rfq_due_on: Date.current + 3)
    assert_equal :waiting, state_of(@first), "the date wins over the 7 days"

    send_to(@second, at: 1.hour.ago)
    @approval.update!(rfq_due_on: Date.current - 1)
    assert_equal :late, state_of(@second)
  end

  test "counts leave out empty states, and unanswered are the ones to remind" do
    send_to(@first, at: 9.days.ago)
    tracking = RfqTracking.new(@approval.reload)

    assert_equal({ late: 1, not_sent: 1 }, tracking.counts)
    assert_equal [@first], tracking.unanswered.map(&:supplier)
    assert_equal 1, tracking.late_count
  end

  test "the page shows the summary, each state and the due date form" do
    send_to(@first, at: 9.days.ago)
    sign_in_as @buyer

    get approval_rfq_invitations_path(@approval)

    assert_response :success
    assert_select "#tracking-title"
    assert_select ".badge", text: /1 · Late/
    assert_select ".badge", text: /1 · Not contacted/
    assert_select "form[action=?] input[type=date]", due_approval_rfq_invitations_path(@approval)
    assert_select "[role=status]", text: /1 supplier has not answered in time/
  end

  test "the buyer sets, changes and clears the answer date; the past is refused" do
    sign_in_as @buyer
    date = Date.current + 10

    patch due_approval_rfq_invitations_path(@approval), params: { rfq_due_on: date.iso8601 }
    assert_equal date, @approval.reload.rfq_due_on

    patch due_approval_rfq_invitations_path(@approval), params: { rfq_due_on: (Date.current - 1).iso8601 }
    assert_equal date, @approval.reload.rfq_due_on
    assert_match(/from today on/, flash[:alert])

    patch due_approval_rfq_invitations_path(@approval), params: { rfq_due_on: "soon" }
    assert_equal date, @approval.reload.rfq_due_on

    patch due_approval_rfq_invitations_path(@approval), params: { rfq_due_on: "" }
    assert_nil @approval.reload.rfq_due_on
  end

  test "only the owner follows the answers up" do
    sign_in_as @approver

    patch due_approval_rfq_invitations_path(@approval), params: { rfq_due_on: (Date.current + 5).iso8601 }
    patch decline_approval_rfq_invitation_path(@approval, @first)
    patch remind_approval_rfq_invitation_path(@approval, @first)

    assert_nil @approval.reload.rfq_due_on
    assert_equal 0, @approval.rfq_invitations.count
  end

  test "declining and reopening from the supplier's page" do
    sign_in_as @buyer
    send_to(@first)

    get approval_rfq_invitation_path(@approval, @first)
    assert_select "header .badge", text: "Waiting" # a blank offer form on the page is not an answer
    assert_select "form[action=?]", decline_approval_rfq_invitation_path(@approval, @first)

    patch decline_approval_rfq_invitation_path(@approval, @first)
    assert_redirected_to approval_rfq_invitations_path(@approval)
    assert_equal :declined, state_of(@first)

    get approval_rfq_invitation_path(@approval, @first)
    assert_select "form[action=?]", reopen_approval_rfq_invitation_path(@approval, @first)
    assert_select "#reminder-title", 0

    patch reopen_approval_rfq_invitation_path(@approval, @first)
    assert_equal :waiting, state_of(@first)
  end

  test "an answered supplier cannot be declined from the page" do
    send_to(@first)
    @approval.offers.create!(supplier: @first, price: 100)
    sign_in_as @buyer

    get approval_rfq_invitation_path(@approval, @first)

    assert_select "form[action=?]", decline_approval_rfq_invitation_path(@approval, @first), 0
  end

  test "the reminder is offered only while waiting, in the supplier's language, with the date" do
    sign_in_as @buyer

    get approval_rfq_invitation_path(@approval, @first)
    assert_select "#reminder-title", 0 # not contacted yet

    send_to(@first)
    @approval.update!(rfq_due_on: Date.current + 4)
    get approval_rfq_invitation_path(@approval, @first)

    assert_select "#reminder-title"
    assert_select "[data-clipboard-text-value*='御中']" # a supplier in Japan: Japanese
    assert_select "a[href*='mailto:sales@first.example']", minimum: 1
    assert_select "section", text: /Answer expected by/
    assert_includes response.body, I18n.l(Date.current + 4, format: :long, locale: :ja)
  end

  test "the reminder text exists in every language, with and without a date" do
    builder = ->(locale) { RfqInvitationBuilder.new(approval: @approval, supplier: @first, locale: locale) }

    assert_includes builder.call("en").reminder_body, "not received your answer"
    assert_includes builder.call("fr").reminder_body, "pas encore reçu votre réponse"
    assert_includes builder.call("ja").reminder_body, "ご回答を頂戴できておりません"
    assert_includes builder.call("en").reminder_body(due_on: Date.new(2026, 12, 25)), "December 25, 2026"
    assert_includes builder.call("en").reminder_subject, "Reminder"
  end

  test "marking the reminder as sent dates it" do
    sign_in_as @buyer
    send_to(@first)

    patch remind_approval_rfq_invitation_path(@approval, @first)

    assert_redirected_to approval_rfq_invitation_path(@approval, @first)
    assert @approval.rfq_invitations.find_by!(supplier: @first).reminded?
    get approval_rfq_invitations_path(@approval)
    assert_select ".small", text: /reminded less than a minute ago/
  end

  test "late suppliers become a To do row, replacing the 'invite' row" do
    sign_in_as @buyer

    get projects_path
    assert_select ".sg-todo-item", text: /Invite the suppliers/

    send_to(@first, at: 9.days.ago)
    get projects_path

    assert_select ".sg-todo-item", text: /have not answered/
    assert_select ".sg-todo-item", text: /1 supplier is late/
    assert_select ".sg-todo-item a[href=?]", approval_rfq_invitations_path(@approval), text: "Send reminders"
    assert_select ".sg-todo-item", text: /Invite the suppliers/, count: 0
  end

  test "the page is translated" do
    send_to(@first, at: 9.days.ago)
    sign_in_as @buyer

    get locale_path("fr")
    get approval_rfq_invitations_path(@approval)
    assert_select ".badge", text: /En retard/

    get locale_path("ja")
    get approval_rfq_invitations_path(@approval)
    assert_select ".badge", text: /期限超過/
  end
end
