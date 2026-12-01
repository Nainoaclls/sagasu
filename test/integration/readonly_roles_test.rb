require "test_helper"
require "rake"

# Auditor and viewer: they read every submitted project, without prices, and change nothing.
class ReadonlyRolesTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @auditor = create_user(role: "auditor", name: "Mika Auditor")
    @viewer = create_user(role: "viewer", name: "Ren Viewer")
    @project = create_ready_project(user: @buyer)
    @project.update!(title: "Tower under review", budget_amount: 900_000, budget_currency: "JPY")
    @draft = create_project(user: @buyer, title: "Secret draft")
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    @supplier = @project.selected_group_suppliers.first.supplier
    @offer = @approval.offers.create!(supplier: @supplier, price: 777_000, currency: "JPY")
    @group = @project.item_groups.first
  end

  test "the roles" do
    assert @auditor.read_only?
    assert @viewer.read_only?
    assert_not @buyer.read_only?
    assert_not @approver.read_only?
    assert_equal %w[buyer approver], User::SELF_SERVICE_ROLES
  end

  test "they read every submitted project and never a draft" do
    [@auditor, @viewer].each do |reader|
      sign_in_as reader

      get projects_path
      assert_select "a[href=?]", project_path(@project), text: /Tower under review/
      assert_select "a[href=?]", project_path(@draft), count: 0

      get project_path(@project)
      assert_response :success
      assert_select ".alert-info", text: /read this project as an? #{reader.role}/

      get project_path(@draft)
      assert_not_equal 200, response.status
    end
  end

  test "they cannot write: no new project, no edit, no submission, no archive, no order" do
    [@auditor, @viewer].each do |reader|
      sign_in_as reader

      get new_project_path
      assert_not_equal 200, response.status
      post projects_path, params: { project: { title: "Mine", materials_text: "Bricks; 10; pcs" } }
      assert_not Project.exists?(title: "Mine")

      patch project_path(@project), params: { project: { title: "Hacked" } }
      patch archive_project_path(@project)
      patch place_order_project_path(@project)
      post duplicate_project_path(@project)
      post generate_project_item_groups_path(@project)
      assert_equal "Tower under review", @project.reload.title
      assert_not @project.archived?
      assert_not @project.closed?
      assert_equal 1, Project.where("title LIKE ?", "Tower under review%").count
    end
  end

  test "they cannot post in the conversation, nor share a review, nor touch suppliers" do
    [@auditor, @viewer].each do |reader|
      sign_in_as reader

      assert_no_difference ["ProjectMessage.count", "Review.count", "Supplier.count"] do
        post project_project_messages_path(@project), params: { project_message: { body: "Hello" } }
        post supplier_reviews_path(@supplier), params: { review: { rating: 4, observation: "x", visibility: "organization" } }
        post suppliers_path, params: { supplier: { name: "New", category: "masonry" } }
        post supplier_import_path
      end
    end
  end

  test "they cannot decide, withdraw or remind" do
    pending = create_ready_project(user: @buyer)
    pending.submit_for_approval!(approver: @approver)
    approval = pending.latest_approval

    [@auditor, @viewer].each do |reader|
      sign_in_as reader
      patch approval_path(approval), params: { approval: { status: "approved" } }
      patch withdraw_approval_path(approval)
      post remind_approval_path(approval)
    end

    assert approval.reload.pending?
  end

  test "no prices anywhere: offers, invitations, exports, purchasing and the comparison stay with the buyer" do
    @group.group_suppliers.first.update!(selected: true)
    [@auditor, @viewer].each do |reader|
      sign_in_as reader

      get approval_rfq_invitations_path(@approval)
      assert_not_equal 200, response.status
      get export_approval_offers_path(@approval, format: :csv)
      assert_not_equal "text/csv", response.media_type
      get purchasing_path
      assert_not_equal 200, response.status
      get document_approval_offer_path(@approval, @offer)
      assert_not_equal 200, response.status
      get purchase_order_approval_path(@approval, format: :pdf)
      assert_not_equal "application/pdf", response.media_type

      get item_group_comparison_path(@group)
      assert_response :success
      assert_no_match(/777,000|¥777/, response.body)
      assert_select "#offer-analysis", count: 0
      post item_group_offer_analysis_path(@group)
      assert_equal 0, AiRun.offer_analysis.count
    end
  end

  test "the auditor reads the conversation, the viewer does not" do
    sign_in_as @auditor
    get project_activity_path(@project)
    assert_response :success

    sign_in_as @viewer
    get project_activity_path(@project)
    assert_not_equal 200, response.status
  end

  test "the auditor gets the approval form and the dossier, the viewer neither" do
    sign_in_as @auditor
    get document_approval_path(@approval, format: :pdf)
    assert_equal "application/pdf", response.media_type
    get dossier_project_path(@project)
    assert_equal "application/pdf", response.media_type

    sign_in_as @viewer
    get document_approval_path(@approval, format: :pdf)
    assert_not_equal "application/pdf", response.media_type
    get dossier_project_path(@project)
    assert_not_equal "application/pdf", response.media_type
  end

  test "the dossier of an auditor carries no price" do
    document = ProjectDossier.new(@project, include_prices: false, locale: "en")
    assert_not_includes document.render.force_encoding("BINARY"), "777"

    sign_in_as @auditor
    get dossier_project_path(@project)
    assert_response :success
  end

  test "they can browse suppliers, without the review form or the buttons to add one" do
    [@auditor, @viewer].each do |reader|
      sign_in_as reader

      get suppliers_path
      assert_response :success
      assert_select "a[href=?]", new_supplier_path, count: 0
      assert_select "a[href=?]", new_supplier_import_path, count: 0

      get supplier_path(@supplier)
      assert_response :success
      assert_select "#review-form-title", count: 0
    end
  end

  test "no approvals queue, no notifications of their own" do
    sign_in_as @auditor

    get approvals_path
    assert_not_equal 200, response.status
    get notifications_path
    assert_response :success
    assert_select ".sg-activity-item", count: 0
  end

  test "a read-only role cannot be asked for when signing up" do
    assert_difference "User.count", 1 do
      post user_registration_path, params: { user: { name: "Sneaky", email: "sneaky@sagasu.test", password: "sagasu123",
                                                     password_confirmation: "sagasu123", role: "auditor" } }
    end
    assert_equal "buyer", User.find_by!(email: "sneaky@sagasu.test").role

    delete destroy_user_session_path
    post user_registration_path, params: { user: { name: "Approving", email: "app@sagasu.test", password: "sagasu123",
                                                   password_confirmation: "sagasu123", role: "approver" } }
    assert_equal "approver", User.find_by!(email: "app@sagasu.test").role
  end

  test "the role cannot be changed from the account page" do
    sign_in_as @buyer

    patch user_registration_path, params: { user: { name: "Aiko Renamed", role: "auditor", current_password: "sagasu123" } }

    assert_equal "buyer", @buyer.reload.role
  end

  test "the account page says what the role is" do
    sign_in_as @auditor
    get edit_user_registration_path
    assert_select ".sg-role-pill", text: "Auditor"

    get locale_path("fr")
    get edit_user_registration_path
    assert_select ".sg-role-pill", text: "Auditeur"
  end

  test "an approver keeps what they decided on, a buyer only sees their own" do
    sign_in_as @approver
    get projects_path
    assert_select "a[href=?]", project_path(@project)
    assert_select "a[href=?]", project_path(@draft), count: 0

    sign_in_as create_user(name: "Other Buyer")
    get projects_path
    assert_select "a[href=?]", project_path(@project), count: 0
  end

  # --- the task that gives the roles

  def role_task
    Rails.application.load_tasks unless Rake::Task.task_defined?("sagasu:role")
    task = Rake::Task["sagasu:role"]
    task.reenable
    task
  end

  test "the task gives a role to an account" do
    ENV["EMAIL"] = @buyer.email.upcase
    ENV["ROLE"] = "auditor"

    output = capture_io { role_task.invoke }.first

    assert_equal "auditor", @buyer.reload.role
    assert_match(/is now auditor/, output)
    assert_match(/read-only role/, output)
  ensure
    ENV.delete("EMAIL")
    ENV.delete("ROLE")
  end

  test "the task refuses an unknown role, an unknown account, no change, and an approver with a decision waiting" do
    ENV["EMAIL"] = @buyer.email
    ENV["ROLE"] = "boss"
    assert_match(/Usage/, capture_io { assert_raises(SystemExit) { role_task.invoke } }.last)

    ENV["ROLE"] = "buyer"
    assert_match(/already buyer/, capture_io { assert_raises(SystemExit) { role_task.invoke } }.last)

    ENV["EMAIL"] = "nobody@sagasu.test"
    ENV["ROLE"] = "viewer"
    assert_match(/No account/, capture_io { assert_raises(SystemExit) { role_task.invoke } }.last)

    waiting = create_ready_project(user: @buyer)
    waiting.submit_for_approval!(approver: @approver)
    ENV["EMAIL"] = @approver.email
    assert_match(/decisions waiting/, capture_io { assert_raises(SystemExit) { role_task.invoke } }.last)
    assert_equal "approver", @approver.reload.role
  ensure
    ENV.delete("EMAIL")
    ENV.delete("ROLE")
  end

  test "the wording exists in the three languages" do
    keys = flat(YAML.load_file(Rails.root.join("config/locales/readonly_roles.en.yml")).dig("en"))
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/readonly_roles.#{locale}.yml")).dig(locale)
      assert_equal keys, flat(file), locale
    end
  end

  def flat(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? flat(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }.sort
  end
end