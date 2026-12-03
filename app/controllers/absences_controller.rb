# An approver going away names a colleague: until they are back, the decisions that come to them (and those
# already waiting) go to that colleague, as a delegation the buyer is told about.
class AbsencesController < ApplicationController
  def update
    authorize :absence
    if current_user.update(absence_params)
      current_user.hand_over_pending_steps!
      redirect_to approvals_path, status: :see_other,
                                  notice: t("absences.flash.set", date: l(current_user.away_until, format: :long),
                                                                  name: current_user.stand_in.name)
    else
      redirect_to approvals_path, alert: current_user.errors.full_messages.to_sentence, status: :see_other
    end
  end

  # Back early: new decisions come to the approver again (those already handed over stay with the colleague)
  def destroy
    authorize :absence
    current_user.update!(away_until: nil, stand_in: nil)
    redirect_to approvals_path, notice: t("absences.flash.back"), status: :see_other
  end

  private

  def absence_params
    params.require(:absence).permit(:away_until, :stand_in_id)
  end
end
