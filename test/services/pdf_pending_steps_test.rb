require "test_helper"

# A circuit halfway through (one approver decided, the next one still to decide) prints in every PDF: only the
# decided steps get a seal. `where.not(a: x, b: y)` means NOT (a AND b), which let the undecided steps through.
class PdfPendingStepsTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @first = create_user(role: "approver", name: "Kenji Approver")
    @second = create_user(role: "approver", name: "Marie Approver")
    @project = create_ready_project(user: @buyer)
    @approval = @project.submit_for_approval!(approvers: [@first, @second], circuit: "sequential")
    @approval.decide_step!(approver: @first, decision: "approved")
  end

  test "the dossier prints a circuit with a step still waiting, in every language" do
    I18n.available_locales.each do |locale|
      assert ProjectDossier.new(@project.reload, include_prices: true, locale: locale).render.start_with?("%PDF"), locale
    end
  end

  test "the approval form prints it too, with only the decided step sealed" do
    I18n.available_locales.each do |locale|
      assert ApprovalDocument.new(@approval.reload, locale: locale).render.start_with?("%PDF"), locale
    end
    assert_equal [@first], ApprovalDocument.new(@approval, locale: :en).send(:decided_steps).map(&:approver)
  end
end
