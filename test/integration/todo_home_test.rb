require "test_helper"

# The "To do" block at the top of the home page: what is waiting for the user, before any number.
class TodoHomeTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
  end

  def sent_and_decided(decision, comment: nil, approver: @approver)
    project = create_ready_project(user: @buyer)
    project.submit_for_approval!(approver: approver)
    project.latest_approval.decide!(decision: decision, comment: comment)
    project
  end

  test "a buyer with no project sees no to-do block, only the welcome" do
    sign_in_as @buyer

    get projects_path

    assert_select ".sg-todo", 0
  end

  test "a draft shows its next step and links to it" do
    project = create_project(user: @buyer)
    sign_in_as @buyer

    get projects_path

    assert_select ".sg-todo-item", 1
    assert_select ".sg-todo-item", text: /Group your materials/
    assert_select ".sg-todo-item a[href=?]", project_path(project)
  end

  test "a returned project shows who returned it and why, escaped" do
    rude = create_user(role: "approver", name: "<b>Boss</b>")
    project = sent_and_decided(:returned, comment: "Add a second mason", approver: rude)
    sign_in_as @buyer

    get projects_path

    assert_select ".sg-todo-item", text: /returned by/
    assert_select ".sg-todo-item", text: /Add a second mason/
    assert_select ".sg-todo-item b", 0
    assert_select ".sg-todo-item a[href=?]", project_path(project), text: "Review"
  end

  test "an approved project with invitations left shows the progress, then disappears once all are sent" do
    project = sent_and_decided(:approved)
    approval = project.latest_approval
    sign_in_as @buyer

    get projects_path
    assert_select ".sg-todo-item", text: /Invite the suppliers/
    assert_select ".sg-todo-item", text: /0 of #{approval.snapshot_supplier_count} invitations sent/
    assert_select ".sg-todo-item a[href=?]", approval_rfq_invitations_path(approval)

    project.selected_group_suppliers.map(&:supplier).uniq.each do |supplier|
      approval.rfq_invitations.create!(supplier: supplier).mark_sent!(by: @buyer)
    end
    get projects_path
    assert_select ".sg-todo-item", text: /Invite the suppliers/, count: 0
  end

  test "the list is capped, returned projects first" do
    6.times { create_project(user: @buyer) }
    sent_and_decided(:returned, comment: "Redo")
    sign_in_as @buyer

    get projects_path

    assert_select ".sg-todo-item", TodoList::LIMIT
    assert_select ".sg-todo-item:first-child", text: /returned by/
  end

  test "nothing to do says so, in words" do
    project = create_ready_project(user: @buyer)
    project.submit_for_approval!(approver: @approver)
    sign_in_as @buyer

    get projects_path

    assert_select ".sg-todo", text: /You are all caught up/
    assert_select ".sg-todo-item", 0
  end

  test "an approver sees how many decisions are waiting, with a link to the queue" do
    2.times { create_ready_project(user: @buyer).submit_for_approval!(approver: @approver) }
    sign_in_as @approver

    get projects_path

    assert_select ".sg-todo-item", text: /2 bidder lists are waiting for your decision/
    assert_select ".sg-todo-item a[href=?]", approvals_path
  end

  test "a buyer never sees the approvals row" do
    create_ready_project(user: @buyer).submit_for_approval!(approver: @approver)
    sign_in_as @buyer

    get projects_path

    assert_select ".sg-todo-item", text: /waiting for your decision/, count: 0
  end

  test "the block renders in French and Japanese" do
    create_project(user: @buyer)
    sign_in_as @buyer

    get locale_path("fr")
    get projects_path
    assert_select ".sg-todo h2", text: /À faire/

    get locale_path("ja")
    get projects_path
    assert_select ".sg-todo h2", text: /やること/
  end
end
