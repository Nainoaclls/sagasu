require "test_helper"

# The next-step bar on the project page, and the "More" menu that holds the rare actions.
class ProjectNextActionTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_project(user: @buyer)
    sign_in_as @buyer
  end

  def group_everything
    group = @project.item_groups.create!(title: "Masonry")
    @project.items.update_all(item_group_id: group.id)
    group
  end

  def assert_next_step(title)
    assert_select ".sg-next-action h2", text: title
    assert_select ".sg-next-action", 1
  end

  test "without materials the bar asks for them and jumps to the section" do
    @project.items.destroy_all

    get project_path(@project)

    assert_next_step "Add your materials"
    assert_select ".sg-next-action a[href='#materials'][data-group-nav-id-param=materials]"
  end

  test "with materials and no group the bar offers the AI grouping button" do
    get project_path(@project)

    assert_next_step "Group your materials"
    assert_select ".sg-next-action form[action=?]", generate_project_item_groups_path(@project)
  end

  test "while the AI groups, the bar says so and offers no button" do
    @project.ai_runs.create!(user: @buyer, kind: :grouping)

    get project_path(@project)

    assert_next_step "The AI is grouping your materials"
    assert_select ".sg-next-action a, .sg-next-action form", 0
  end

  test "leftover materials come before the suppliers" do
    @project.item_groups.create!(title: "Masonry")

    get project_path(@project)

    assert_next_step "Place the remaining materials"
    assert_select ".sg-next-action", text: /2 materials are not in a group yet/
  end

  test "grouped materials without suppliers send the buyer to the groups" do
    group_everything

    get project_path(@project)

    assert_next_step "Choose your suppliers"
    assert_select ".sg-next-action a[href='#groups']"
  end

  test "once suppliers are chosen, the bar points to the bidder list" do
    group_everything.group_suppliers.create!(supplier: create_supplier, selected: true)

    get project_path(@project)

    assert_next_step "Send for approval"
    assert_select ".sg-next-action a[href='#bidder_list']"
  end

  test "a returned project gets its next step again" do
    group_everything.group_suppliers.create!(supplier: create_supplier, selected: true)
    @project.submit_for_approval!(approver: @approver)
    @project.approvals.last.decide!(decision: :returned, comment: "Add a second bidder")

    get project_path(@project)

    assert_next_step "Send for approval"
  end

  test "there is no bar while the project waits for the approver, nor for them" do
    group_everything.group_suppliers.create!(supplier: create_supplier, selected: true)
    @project.submit_for_approval!(approver: @approver)

    get project_path(@project)
    assert_select ".sg-next-action", 0

    sign_in_as @approver
    get project_path(@project)
    assert_select ".sg-next-action", 0
  end

  test "the bar follows the project when materials or suppliers change, without a reload" do
    @project.items.destroy_all
    post project_items_path(@project), params: { items: { materials_text: "Facing bricks; 50000; pcs" } }, as: :turbo_stream

    assert_turbo_stream action: :replace, target: "next_action" do
      assert_select "h2", text: "Group your materials"
    end

    link = group_everything.group_suppliers.create!(supplier: create_supplier, ai_suggested: true, source: :ai)
    patch group_supplier_path(link), params: { group_supplier: { selected: true } }, as: :turbo_stream

    assert_turbo_stream action: :replace, target: "next_action" do
      assert_select "h2", text: "Send for approval"
    end
  end

  test "edit, duplicate and delete sit in the More menu" do
    get project_path(@project)

    assert_select ".dropdown button[aria-label=More]"
    assert_select ".dropdown-menu a[href=?]", edit_project_path(@project)
    assert_select ".dropdown-menu form[action=?]", duplicate_project_path(@project)
    assert_select ".dropdown-menu form[action=?] button.text-danger", project_path(@project)
  end

  test "the bar renders in French and Japanese" do
    get locale_path("fr")
    get project_path(@project)
    assert_select ".sg-next-action h2", text: "Regroupez vos matériaux"

    get locale_path("ja")
    get project_path(@project)
    assert_select ".sg-next-action h2", text: "資材をグループ化しましょう"
  end
end
