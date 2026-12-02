require "test_helper"

# A circuit the buyer saved under a name: it fills the submission form, and it is only a shortcut.
class ApprovalCircuitsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @marie = create_user(role: "approver", name: "Marie Approver")
    @kenji = create_user(role: "approver", name: "Kenji Approver")
    @hiroshi = create_user(role: "approver", name: "Hiroshi Approver")
    @project = create_ready_project(user: @buyer)
    sign_in_as @buyer
  end

  def send_for_approval(**approval)
    post project_approvals_path(@project), params: { approval: approval }
  end

  test "a circuit keeps the people in the order saved, and who is no longer an approver drops out" do
    circuit = ApprovalCircuit.create!(user: @buyer, name: "Site then board", circuit: "sequential",
                                      approver_ids: [@kenji.id, @marie.id, @hiroshi.id])

    assert_equal [@kenji, @marie, @hiroshi], circuit.approvers

    @marie.update!(role: "buyer")
    assert_equal [@kenji, @hiroshi], circuit.reload.approvers
  end

  test "a circuit needs a name and a person, and a name is not used twice (whatever its case)" do
    assert_not ApprovalCircuit.new(user: @buyer, name: "", approver_ids: [@kenji.id]).valid?
    empty = ApprovalCircuit.new(user: @buyer, name: "Empty", approver_ids: [])
    assert_not empty.valid?
    assert_equal ["needs at least one approver"], empty.errors.messages_for(:approver_ids)

    ApprovalCircuit.create!(user: @buyer, name: "Board", approver_ids: [@kenji.id])
    assert_not ApprovalCircuit.new(user: @buyer, name: "board", approver_ids: [@kenji.id]).valid?
    elsewhere = ApprovalCircuit.new(user: create_user, name: "Board", approver_ids: [@kenji.id])
    assert elsewhere.valid?, elsewhere.errors.full_messages.to_sentence
  end

  test "the form can save the circuit it sends, with its order and mode" do
    send_for_approval(approver_ids: [@kenji.id, @marie.id], circuit: "sequential", save_circuit_as: "  Site then board ")

    saved = @buyer.approval_circuits.sole
    assert_equal ["Site then board", "sequential", [@kenji.id, @marie.id]], [saved.name, saved.circuit, saved.approver_ids]
    assert_equal 2, @project.reload.latest_approval.steps.count
  end

  test "saving under a name already used replaces that circuit" do
    ApprovalCircuit.create!(user: @buyer, name: "Board", approver_ids: [@marie.id])

    send_for_approval(approver_ids: [@kenji.id], circuit: "parallel", save_circuit_as: "BOARD")

    assert_equal 1, @buyer.approval_circuits.count
    assert_equal [@kenji.id], @buyer.approval_circuits.first.approver_ids
  end

  test "nothing is saved without a name, nor when the submission fails" do
    send_for_approval(approver_ids: [@kenji.id], circuit: "parallel")
    assert_equal 0, @buyer.approval_circuits.count

    other = create_ready_project(user: @buyer)
    post project_approvals_path(other), params: { approval: { approver_ids: [""], save_circuit_as: "Nobody" } }
    assert_equal 0, @buyer.approval_circuits.count
  end

  test "choosing a saved circuit alone sends to its people, in its order and its mode (no JavaScript needed)" do
    circuit = ApprovalCircuit.create!(user: @buyer, name: "Site then board", circuit: "sequential",
                                      approver_ids: [@kenji.id, @marie.id])

    send_for_approval(saved_circuit_id: circuit.id, circuit: "parallel") # the radio always sends its default

    approval = @project.reload.latest_approval
    assert approval.sequential?
    assert_equal [@kenji, @marie], approval.steps.map(&:approver)
    assert_equal "pending", approval.steps.first.status
    assert_equal "waiting", approval.steps.second.status
  end

  test "people picked in the form win over the saved circuit chosen" do
    circuit = ApprovalCircuit.create!(user: @buyer, name: "Board", approver_ids: [@kenji.id, @marie.id])

    send_for_approval(saved_circuit_id: circuit.id, approver_ids: [@hiroshi.id], circuit: "parallel")

    assert_equal [@hiroshi], @project.reload.latest_approval.steps.map(&:approver)
  end

  test "someone else's circuit cannot be used" do
    other_buyer = create_user(name: "Other Buyer")
    theirs = ApprovalCircuit.create!(user: other_buyer, name: "Theirs", approver_ids: [@kenji.id])

    send_for_approval(saved_circuit_id: theirs.id)

    assert_nil @project.reload.latest_approval
    assert_match(/Choose who should approve/, flash[:alert])
  end

  test "a saved circuit whose people are all gone sends nothing" do
    circuit = ApprovalCircuit.create!(user: @buyer, name: "Gone", approver_ids: [@marie.id])
    @marie.update!(role: "buyer")

    send_for_approval(saved_circuit_id: circuit.id)

    assert_nil @project.reload.latest_approval
  end

  test "the submission form lists the saved circuits, with what fills the form" do
    @project.update!(title: "Ready")
    circuit = ApprovalCircuit.create!(user: @buyer, name: "Site then board", circuit: "sequential",
                                      approver_ids: [@kenji.id, @marie.id])
    get project_path(@project)

    assert_select "[data-controller=saved-circuit] select[name='approval[saved_circuit_id]']"
    option = css_select("select[name='approval[saved_circuit_id]'] option[value='#{circuit.id}']").first
    assert_equal "sequential", option["data-circuit"]
    assert_equal [@kenji.id, @marie.id], JSON.parse(option["data-approvers"])
    assert_select "input[name='approval[save_circuit_as]']"
  end

  test "someone with no saved circuit sees no selector, only the field to save one" do
    get project_path(@project)

    assert_select "select[name='approval[saved_circuit_id]']", count: 0
    assert_select "input[name='approval[save_circuit_as]']"
  end

  test "another buyer's circuits are not on my form" do
    ApprovalCircuit.create!(user: create_user(name: "Other Buyer"), name: "Secret board", approver_ids: [@kenji.id])

    get project_path(@project)

    assert_no_match(/Secret board/, response.body)
  end

  test "a circuit is forgotten by its owner only" do
    circuit = ApprovalCircuit.create!(user: @buyer, name: "Board", approver_ids: [@kenji.id])

    sign_in_as create_user(name: "Stranger")
    assert_no_difference "ApprovalCircuit.count" do
      delete approval_circuit_path(circuit)
    end

    sign_in_as @buyer
    assert_difference "ApprovalCircuit.count", -1 do
      delete approval_circuit_path(circuit)
    end
    assert_match(/forgotten/, flash[:notice])
  end

  test "the people of a deleted account do not stop the circuit being used" do
    circuit = ApprovalCircuit.create!(user: @buyer, name: "Board", approver_ids: [@kenji.id, 999_999_999])

    assert_equal [@kenji], circuit.approvers
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/approval_circuits.en.yml")).dig("en", "approval_circuits")
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/approval_circuits.#{locale}.yml")).dig(locale, "approval_circuits")
      assert_equal keys.keys.sort, file.keys.sort, locale
      assert_equal keys["flash"].keys, file["flash"].keys
      assert I18n.exists?("activerecord.errors.models.approval_circuit.attributes.approver_ids.none", locale), locale
    end
  end
end