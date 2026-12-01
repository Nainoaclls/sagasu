require "test_helper"

# A finished project can be put away: out of the lists and the To do, nothing lost.
class ProjectArchiveTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.update!(title: "Old tower")
    sign_in_as @buyer
  end

  def approve!
    @project.submit_for_approval!(approver: @approver)
    @project.latest_approval.decide!(decision: :approved)
    @project.reload
  end

  test "putting it away takes it out of the list, and nothing is deleted" do
    patch archive_project_path(@project)

    assert_redirected_to projects_path
    assert_match(/put away/, flash[:notice])
    assert @project.reload.archived?
    assert_equal 1, Project.where(id: @project.id).count

    get projects_path
    assert_select "article, .sg-project-card", text: /Old tower/, count: 0
    assert_select "a[href=?]", projects_path(archived: 1), text: /1 archived project/
  end

  test "the archived list shows it, and bringing it back puts it in the lists again" do
    @project.archive!

    get projects_path(archived: 1)
    assert_select "p", text: /Archived projects/
    assert_select "a[href=?]", project_path(@project), text: /Old tower/

    patch unarchive_project_path(@project)
    assert_redirected_to project_path(@project)
    assert_not @project.reload.archived?

    get projects_path
    assert_select "a[href=?]", project_path(@project), text: /Old tower/
    assert_select "a[href=?]", projects_path(archived: 1), count: 0
  end

  test "the project page says it is put away, with a way back" do
    @project.archive!

    get project_path(@project)

    assert_select ".alert", text: /put away on/
    assert_select "form[action=?]", unarchive_project_path(@project)
    assert_select "form[action=?]", archive_project_path(@project), count: 0
  end

  test "the archive button is in the menu of a live project" do
    get project_path(@project)

    assert_select "form[action=?][data-turbo-confirm*='Old tower']", archive_project_path(@project)
  end

  test "a project waiting for the approvers cannot be put away" do
    @project.submit_for_approval!(approver: @approver)

    patch archive_project_path(@project)
    assert_not @project.reload.archived?

    error = assert_raises(ActiveRecord::RecordInvalid) { @project.archive! }
    assert_match(/waiting on it/, error.message)
  end

  test "an approved project, even with its order placed, can be put away" do
    approve!
    @project.update!(closed_at: Time.current)

    patch archive_project_path(@project)

    assert @project.reload.archived?
  end

  test "an archived project asks nothing: no To do and no palette entry" do
    approve!
    @project.latest_approval.update!(rfq_due_on: Date.current + 3)
    get projects_path
    assert_select ".sg-todo-item", text: /Old tower/

    @project.archive!
    get projects_path
    assert_select ".sg-todo-item", text: /Old tower/, count: 0

    get palette_path
    assert_no_match(/Old tower/, response.body)
  end

  test "no follow-up notification for a project put away" do
    approve!
    approval = @project.latest_approval
    supplier = @project.selected_group_suppliers.first.supplier
    approval.rfq_invitations.create!(supplier: supplier, sent_at: 5.days.ago, user: @buyer)
    @project.archive!

    assert_no_difference -> { @buyer.notifications.count } do
      SupplierFollowupJob.perform_now
    end

    @project.unarchive!
    assert_difference -> { @buyer.notifications.count }, 1 do
      SupplierFollowupJob.perform_now
    end
  end

  test "only the buyer who owns it" do
    sign_in_as create_user(name: "Stranger")
    patch archive_project_path(@project)
    assert_not @project.reload.archived?

    sign_in_as @approver
    patch archive_project_path(@project)
    assert_not @project.reload.archived?

    @project.archive!
    sign_in_as create_user(name: "Stranger")
    patch unarchive_project_path(@project)
    assert @project.reload.archived?
  end

  test "an archived project stays visible to its approvers by its page, not by their lists" do
    approve!
    @project.archive!
    sign_in_as @approver

    get project_path(@project)
    assert_response :success

    get projects_path
    assert_select "a[href=?]", project_path(@project), count: 0
  end

  test "the wording exists in the three languages" do
    keys = flat(YAML.load_file(Rails.root.join("config/locales/project_archive.en.yml")).dig("en", "project_archive"))
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/project_archive.#{locale}.yml")).dig(locale, "project_archive")
      assert_equal keys, flat(file), locale
    end
  end

  def flat(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? flat(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }
        .reject { |key| key.end_with?(".one") }.sort
  end
end