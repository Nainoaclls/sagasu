# The documents of a project (plans, specifications): PDF or image. The buyer attaches and removes them while the
# list can still be edited; whoever may read the project downloads them. The suppliers invited get the ones that were
# attached when the list was sent (see Approval#snapshot_documents), from their private link.
class ProjectDocumentsController < ApplicationController
  before_action :set_project

  def create
    authorize @project, :edit_content?
    files = Array(params[:documents]).select { |file| file.respond_to?(:original_filename) }
    return back(alert: t("project_documents.flash.none")) if files.empty?

    if @project.documents.attach(files)
      back(notice: t("project_documents.flash.added", count: files.size))
    else
      reasons = @project.errors.full_messages_for(:documents).to_sentence
      back(alert: reasons.presence || t("project_documents.flash.failed"))
    end
  end

  def show
    authorize @project, :show?
    document = @project.documents.find(params[:id])
    redirect_to rails_blob_path(document.blob, disposition: "attachment"), status: :see_other
  end

  def destroy
    authorize @project, :edit_content?
    document = @project.documents.find(params[:id])
    return back(alert: t("project_documents.flash.in_use")) if sent_to_suppliers?(document)

    document.purge
    back(notice: t("project_documents.flash.removed", name: document.filename.to_s))
  end

  private

  def set_project
    @project = Project.find(params[:project_id])
  end

  # A document the suppliers were invited with (an approved list) stays: their link still points to it
  def sent_to_suppliers?(document)
    @project.approvals.approved.any? do |approval|
      approval.snapshot_documents.any? { |entry| entry["blob_id"] == document.blob_id }
    end
  end

  def back(**flash)
    redirect_to project_path(@project), status: :see_other, **flash
  end
end
