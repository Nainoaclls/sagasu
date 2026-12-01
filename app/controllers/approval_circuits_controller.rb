# The buyer forgets a circuit they saved (the submission form offers the others).
class ApprovalCircuitsController < ApplicationController
  def destroy
    circuit = ApprovalCircuit.find(params[:id])
    authorize circuit
    circuit.destroy!
    redirect_back_or_to projects_path, notice: t("approval_circuits.flash.deleted", name: circuit.name),
                                       status: :see_other
  end
end
