require "test_helper"

# "My projects": each card shows the four steps, where the project stopped, and a link back to that step.
class ProjectCardStepsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_project(user: @buyer)
    sign_in_as @buyer
  end

  test "a project with materials but no groups stopped at Groups, and the owner can go straight back to it" do
    get projects_path

    assert_select ".sg-card-steps li", 4
    assert_select ".sg-card-steps li.is-done", 1
    assert_select ".sg-card-steps li.is-current[aria-current=step]", /Groups/
    assert_select "a.sg-card-continue[href='#{project_path(@project, anchor: 'groups')}']", /Continue: Groups/
  end

  test "an approver sees the steps but no link to continue" do
    approver = create_user(name: "Ken Approver", role: :approver)
    group = @project.item_groups.create!(title: "Masonry")
    @project.items.update_all(item_group_id: group.id)
    group.group_suppliers.create!(supplier: create_supplier, selected: true, source: :search)
    @project.submit_for_approval!(approver: approver)
    sign_in_as approver

    get projects_path

    assert_select ".sg-card-steps li.is-done", 3
    assert_select ".sg-card-steps li.is-current", /Approval/
    assert_select "a.sg-card-continue", 0
  end
end
