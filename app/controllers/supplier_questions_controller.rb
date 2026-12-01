# The buyer answers a question a supplier asked from their reply page.
class SupplierQuestionsController < ApplicationController
  def update
    question = SupplierQuestion.find(params[:id])
    authorize question
    answer = params.dig(:supplier_question, :answer).to_s.strip
    return back_to_invitations(question, alert: t("supplier_questions.flash.empty")) if answer.blank?

    question.answer!(answer, shared: params.dig(:supplier_question, :shared) == "1", by: current_user)
    key = question.shared? ? "shared" : "private"
    back_to_invitations(question, notice: t("supplier_questions.flash.#{key}"))
  rescue ActiveRecord::RecordInvalid => e
    back_to_invitations(question, alert: e.record.errors.full_messages.to_sentence)
  end

  private

  def back_to_invitations(question, **flash)
    redirect_to approval_rfq_invitations_path(question.approval), status: :see_other, **flash
  end
end
