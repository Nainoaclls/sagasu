require "test_helper"

# An approver away names a stand-in: decisions waiting and those that arrive meanwhile go to the stand-in,
# as a delegation the buyer is told about.
class AbsencesTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @ken = create_user(name: "Ken Approver", role: :approver)
    @mei = create_user(name: "Mei Approver", role: :approver)
    @project = create_ready_project(user: @buyer)
  end

  def away!(user, stand_in:, until_date: 5.days.from_now.to_date)
    user.update!(away_until: until_date, stand_in: stand_in)
  end

  test "a submission to an approver away goes to the stand-in, and the buyer is told" do
    away!(@ken, stand_in: @mei)
    approval = @project.submit_for_approval!(approver: @ken)

    step = approval.steps.first
    assert_equal @mei, step.approver
    assert_equal @ken, step.delegated_from
    assert Notification.submitted.exists?(user: @mei)
    assert_not Notification.submitted.exists?(user: @ken)
    assert Notification.delegated.exists?(user: @buyer, actor: @ken)
  end

  test "in sequence, the next approver away hands over when their turn comes" do
    away!(@mei, stand_in: create_user(name: "Rin Approver", role: :approver))
    approval = @project.submit_for_approval!(approvers: [@ken, @mei], circuit: "sequential")
    assert_equal @mei, approval.steps.second.approver

    approval.decide_step!(approver: @ken, decision: "approved")
    assert_equal "Rin Approver", approval.steps.second.reload.approver.name
  end

  test "no hand-over when the stand-in is away too, already in the circuit, or the absence is over" do
    away!(@mei, stand_in: @ken)
    away!(@ken, stand_in: @mei)
    assert_equal @ken, @project.submit_for_approval!(approver: @ken).steps.first.approver

    @mei.update!(away_until: nil, stand_in: nil)
    assert_equal @mei, @ken.acting_stand_in
    travel(6.days) { assert_nil @ken.acting_stand_in }
  end

  test "going away from the queue hands the waiting decisions over; coming back stops new ones" do
    approval = @project.submit_for_approval!(approver: @ken)
    sign_in_as @ken

    get approvals_path
    assert_select "form[action='#{absence_path}']"
    patch absence_path, params: { absence: { away_until: 3.days.from_now.to_date, stand_in_id: @mei.id } }
    assert_redirected_to approvals_path
    assert_equal @mei, approval.steps.first.reload.approver

    follow_redirect!
    assert_select "[role=status]", /new decisions go to Mei Approver/
    delete absence_path
    assert_not @ken.reload.away?
  end

  test "an absence needs a colleague, a date not in the past, and only approvers have one" do
    assert_not @ken.update(away_until: 2.days.from_now.to_date, stand_in: nil)
    assert_not @ken.update(away_until: 2.days.from_now.to_date, stand_in: @ken)
    assert_not @ken.update(away_until: 2.days.ago.to_date, stand_in: @mei)

    sign_in_as @buyer
    patch absence_path, params: { absence: { away_until: 3.days.from_now.to_date, stand_in_id: @mei.id } }
    assert_nil @buyer.reload.away_until
  end
end
