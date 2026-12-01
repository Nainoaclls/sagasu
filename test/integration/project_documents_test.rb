require "test_helper"

# The documents of a project (plans, specifications): the buyer attaches them, the suppliers invited get the ones
# attached when the list was sent, from their private link.
class ProjectDocumentsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    sign_in_as @buyer
  end

  def pdf
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/quote.pdf"), "application/pdf")
  end

  def text_file
    Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/quote.txt"), "text/plain")
  end

  def attach_pdf(name = "plan.pdf")
    @project.documents.attach(io: StringIO.new("%PDF-1.4\nplan"), filename: name, content_type: "application/pdf")
  end

  test "the buyer adds documents to a project that can still be edited" do
    post project_documents_path(@project), params: { documents: [pdf] }

    assert_redirected_to project_path(@project)
    assert_match(/1 document added/, flash[:notice])
    assert_equal ["quote.pdf"], @project.reload.documents.map { |document| document.filename.to_s }

    get project_path(@project, locale: nil)
    assert_select "#documents a", text: "quote.pdf"
    assert_select "#documents input[type=file][multiple]"
  end

  test "several at once, and no file at all" do
    post project_documents_path(@project), params: { documents: [pdf, pdf] }
    assert_equal 2, @project.reload.documents.count

    post project_documents_path(@project)
    assert_match(/Choose a file first/, flash[:alert])
  end

  test "a text file, or one too heavy, is refused and nothing is attached" do
    post project_documents_path(@project), params: { documents: [text_file] }

    assert_equal 0, @project.reload.documents.count
    assert_match(/must be a PDF, PNG or JPEG/, flash[:alert])

    big = @project.documents.attach(io: StringIO.new("%PDF-1.4\n" + ("a" * Project::MAX_DOCUMENT_SIZE)),
                                    filename: "big.pdf", content_type: "application/pdf")
    assert_not big
    assert_includes @project.errors.full_messages_for(:documents).to_sentence, "10 MB or less"
  end

  test "not more than ten" do
    Project::MAX_DOCUMENTS.times { |n| attach_pdf("plan-#{n}.pdf") }

    post project_documents_path(@project), params: { documents: [pdf] }

    assert_equal Project::MAX_DOCUMENTS, @project.reload.documents.count
    assert_match(/limited to 10/, flash[:alert])
    get project_path(@project)
    assert_select "#documents input[type=file]", count: 0
  end

  test "the buyer removes a document" do
    attach_pdf
    document = @project.documents.first

    delete project_document_path(@project, document)

    assert_equal 0, @project.reload.documents.count
    assert_match(/plan.pdf.*removed/, flash[:notice])
  end

  test "approvers read the documents of a project they were asked about, and cannot change them" do
    attach_pdf
    @project.submit_for_approval!(approver: @approver)
    document = @project.documents.first

    sign_in_as @approver
    get project_path(@project)
    assert_select "#documents a", text: "plan.pdf"
    assert_select "#documents form", count: 0

    get project_document_path(@project, document)
    assert_response :see_other
    assert_match(/rails\/active_storage\/blobs\/redirect/, response.location)

    post project_documents_path(@project), params: { documents: [pdf] }
    delete project_document_path(@project, document)
    assert_equal 1, @project.reload.documents.count
  end

  test "an auditor reads them, a stranger does not" do
    attach_pdf
    @project.submit_for_approval!(approver: @approver)
    document = @project.documents.first

    sign_in_as create_user(role: "auditor", name: "Mika Auditor")
    get project_document_path(@project, document)
    assert_response :see_other

    sign_in_as create_user(name: "Stranger")
    get project_document_path(@project, document)
    assert_no_match(/active_storage/, response.location.to_s, "a stranger is sent away, not to the file")
  end

  test "documents cannot be changed once the list was sent" do
    attach_pdf
    @project.submit_for_approval!(approver: @approver)

    post project_documents_path(@project), params: { documents: [pdf] }
    delete project_document_path(@project, @project.documents.first)

    assert_equal 1, @project.reload.documents.count
  end

  test "the snapshot keeps the documents attached when the list was sent" do
    attach_pdf
    @project.submit_for_approval!(approver: @approver)
    approval = @project.latest_approval

    entry = approval.snapshot_documents.sole
    assert_equal ["plan.pdf", "application/pdf"], [entry["filename"], entry["content_type"]]
    assert_equal @project.documents.first.blob_id, entry["blob_id"]
  end

  test "a document that went out with an approved list stays, even if the list comes back to be edited" do
    attach_pdf
    @project.submit_for_approval!(approver: @approver)
    @project.latest_approval.decide!(decision: :approved)
    @project.update_columns(status: "returned") # the buyer can edit again
    document = @project.documents.first

    delete project_document_path(@project, document)

    assert_equal 1, @project.reload.documents.count
    assert_match(/stays/, flash[:alert])
  end

  test "the supplier sees the documents of the request on their page, and downloads them with their link" do
    attach_pdf
    @project.submit_for_approval!(approver: @approver)
    approval = @project.latest_approval
    approval.decide!(decision: :approved)
    supplier = @project.selected_group_suppliers.first.supplier
    token = approval.rfq_invitations.create!(supplier: supplier).reply_token
    blob_id = @project.documents.first.blob_id
    delete destroy_user_session_path

    get supplier_reply_path(token, lang: "en")
    assert_select "#documents", text: /Documents with the request.*plan\.pdf/m

    get supplier_reply_document_path(token, blob_id)
    assert_response :see_other
    assert_match(/rails\/active_storage\/blobs\/redirect/, response.location)
  end

  test "a supplier cannot fetch a document that was not sent with their request, nor one of another project" do
    @project.submit_for_approval!(approver: @approver)
    approval = @project.latest_approval
    approval.decide!(decision: :approved)
    supplier = @project.selected_group_suppliers.first.supplier
    token = approval.rfq_invitations.create!(supplier: supplier).reply_token
    attach_pdf("added-after.pdf") # attached after the list was sent: not in the snapshot
    other = create_project(user: create_user(name: "Other Buyer"))
    other.documents.attach(io: StringIO.new("%PDF-1.4\nsecret"), filename: "secret.pdf", content_type: "application/pdf")
    delete destroy_user_session_path

    get supplier_reply_document_path(token, @project.documents.first.blob_id)
    assert_response :not_found
    get supplier_reply_document_path(token, other.documents.first.blob_id)
    assert_response :not_found
    get supplier_reply_document_path("a" * 24, 1)
    assert_response :not_found
    get supplier_reply_path(token, lang: "en")
    assert_select "#documents", count: 0
  end

  test "the wording exists in the three languages" do
    en = YAML.load_file(Rails.root.join("config/locales/project_documents.en.yml")).fetch("en")
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/project_documents.#{locale}.yml")).fetch(locale)
      assert_equal en["project_documents"].keys.sort, file["project_documents"].keys.sort, locale
      assert_equal en["project_documents"]["flash"].keys.sort, file["project_documents"]["flash"].keys.sort, locale
      assert_equal en.dig("supplier_reply", "documents").keys, file.dig("supplier_reply", "documents").keys
      %w[too_many type too_big].each do |key|
        assert I18n.exists?("activerecord.errors.models.project.attributes.documents.#{key}", locale), "#{locale} #{key}"
      end
    end
  end
end