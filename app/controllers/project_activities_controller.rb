# Project activity page: the project's history for its owner and the approvers it was sent to.
class ProjectActivitiesController < ApplicationController
  def show
    @project = Project.find(params[:project_id])
    authorize @project, :activity?
    # Opening the conversation is reading its new messages
    current_user.notifications.unread.message.where(project: @project).find_each(&:mark_read!)
    @events = ProjectTimeline.new(@project).events
  end
end
