require "test_helper"

# One button asks the AI for suppliers for every group of the project, and documents open in a new tab.
class SuggestAllTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_project(user: @buyer)
    @masonry = @project.item_groups.create!(title: "Masonry")
    @steel = @project.item_groups.create!(title: "Steel")
    sign_in_as @buyer
  end

  test "the groups header has one suggest button and the group cards have none" do
    get project_path(@project)

    assert_select "form[action='#{suggest_suppliers_project_item_groups_path(@project)}']", count: 1
    assert_select "form[action='#{suggest_item_group_group_suppliers_path(@masonry)}']", count: 0
  end

  test "one click starts a search for every group" do
    assert_enqueued_jobs 2, only: SuggestSuppliersJob do
      post suggest_suppliers_project_item_groups_path(@project), as: :turbo_stream
    end

    assert_equal [@masonry.id, @steel.id].sort, @project.ai_runs.supplier_suggestion.pluck(:item_group_id).sort
    assert_turbo_stream(action: :replace, target: "groups") { assert_select ".sg-ai-working", count: 2 }
    assert_turbo_stream(action: :append, target: "toasts") { assert_select ".sg-toast", /2 groups/ }
  end

  test "groups already being searched are skipped, and the button goes once all are" do
    @project.ai_runs.create!(user: @buyer, kind: :supplier_suggestion, item_group: @masonry)

    assert_enqueued_jobs 1, only: SuggestSuppliersJob do
      post suggest_suppliers_project_item_groups_path(@project)
    end
    assert_redirected_to project_path(@project)

    assert_no_enqueued_jobs(only: SuggestSuppliersJob) { post suggest_suppliers_project_item_groups_path(@project) }
    follow_redirect!
    assert_match "already searching for every group", response.body
    assert_select "form[action='#{suggest_suppliers_project_item_groups_path(@project)}']", count: 0
  end

  test "only the project owner can start it" do
    sign_in_as create_user(name: "Other Buyer")

    assert_no_enqueued_jobs(only: SuggestSuppliersJob) { post suggest_suppliers_project_item_groups_path(@project) }
    assert_equal 0, @project.ai_runs.count
  end

  test "document links open in a new tab" do
    get project_activity_path(@project)

    assert_select "a[href='#{dossier_project_path(@project, format: :pdf)}'][target='_blank'][rel='noopener']"
  end
end
