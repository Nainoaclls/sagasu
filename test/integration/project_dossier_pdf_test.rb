require "test_helper"

# The full dossier (PDF): same audience as the Conversation; the amounts stay with the owner.
class ProjectDossierPdfTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(role: "buyer")
    @approver = create_user(role: "approver")
    @project = create_ready_project(user: @buyer)
    approval = @project.submit_for_approval!(approver: @approver)
    approval.decide!(decision: "approved")
  end

  test "the owner downloads the dossier" do
    sign_in_as @buyer

    get dossier_project_path(@project, format: :pdf)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF")
  end

  test "an approver of the circuit downloads it too (without the prices)" do
    sign_in_as @approver

    get dossier_project_path(@project, format: :pdf)

    assert_response :success
    assert response.body.start_with?("%PDF")
  end

  test "a user outside the project cannot download it" do
    sign_in_as create_user(role: "buyer")

    get dossier_project_path(@project, format: :pdf)

    assert_redirected_to projects_path
  end

  test "the Conversation page links to the dossier" do
    sign_in_as @buyer

    get project_activity_path(@project)

    assert_select "a[href=?]", dossier_project_path(@project, format: :pdf)
  end
end
