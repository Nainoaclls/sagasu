# Project conversation page: the project's history and messages for its owner and the approvers it was sent to.
class ProjectActivitiesController < ApplicationController
  def show
    @project = Project.find(params[:project_id])
    authorize @project, :activity?
    # Opening the conversation is reading its new messages
    mark_messages_read
    @events = ProjectTimeline.new(@project).events
  end

  # Called by the page itself when a message arrives live while it is on screen (conversation_controller.js)
  def read
    @project = Project.find(params[:project_id])
    authorize @project, :activity?
    mark_messages_read
    head :no_content
  end

  private

  def mark_messages_read
    current_user.notifications.unread.message.where(project: @project).find_each(&:mark_read!)
  end
end
