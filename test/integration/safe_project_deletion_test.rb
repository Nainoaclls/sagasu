require "test_helper"

# Deleting a project: only an untouched draft, checked again under a lock, and never one that reviews were written
# for (they would lose their audience). Archiving is the way out.
class SafeProjectDeletionTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @colleague = create_user(name: "Yuki Buyer")
    @project = create_project(user: @buyer)
    sign_in_as @buyer
  end

  def project_review!
    Review.create!(user: @colleague, supplier: create_supplier, project: @project, visibility: "project",
                   rating: 4, comment: "Seen on this project only")
  end

  test "an untouched draft is deleted with its materials" do
    assert_difference -> { Project.count }, -1 do
      delete project_path(@project)
    end
    assert_redirected_to projects_path
  end

  test "a draft that reviews were written for is kept, with its reviews, and the menu says why" do
    review = project_review!

    get project_path(@project)
    assert_select "form[action=?] button", project_path(@project), text: /Delete/, count: 0
    assert_select ".dropdown-item-text", text: /archive it instead/

    assert_no_difference -> { Project.count } do
      delete project_path(@project)
    end
    assert_equal @project, review.reload.project
  end

  test "a review arriving between the page and the click stops the deletion" do
    get project_path(@project)
    assert_select "form[action=?]", project_path(@project) # the button was offered
    project_review!

    assert_no_difference -> { Project.count } do
      delete project_path(@project)
    end
    assert_response :redirect
  end

  test "a submitted project is never deleted" do
    project = create_ready_project(user: @buyer)
    project.submit_for_approval!(approver: create_user(role: "approver"))

    assert_no_difference -> { Project.count } do
      delete project_path(project)
    end
  end

  test "the texts are in every language" do
    I18n.available_locales.each do |locale|
      %w[has_reviews refused].each { |key| assert I18n.exists?("safe_deletion.#{key}", locale), "#{key} #{locale}" }
    end
  end
end
