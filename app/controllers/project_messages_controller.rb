# The project conversation: the buyer and the approvers discuss a project. Text only, no bots.
class ProjectMessagesController < ApplicationController
  # Chat bursts are cheap but noisy: a few messages per minute per user.
  rate_limit to: 10, within: 1.minute, only: :create,
             by: -> { current_user.id },
             store: Rails.configuration.x.rate_limit_store || Rails.cache,
             with: -> { respond_rate_limited }

  def create
    @project = Project.find(params[:project_id])
    @message = @project.project_messages.build(user: current_user, body: params.dig(:project_message, :body),
                                               supplier_id: params.dig(:project_message, :supplier_id).presence)
    authorize @message
    return supplier_comment if @message.supplier_id

    if @message.save
      respond_to do |format|
        format.turbo_stream { render turbo_stream: form_stream(@project.project_messages.build) }
        format.html { redirect_to project_activity_path(@project, anchor: "composer"), status: :see_other }
      end
    else
      respond_to do |format|
        format.turbo_stream { render turbo_stream: form_stream(@message), status: :unprocessable_entity }
        format.html do
          redirect_to project_activity_path(@project, anchor: "composer"),
                      alert: @message.errors.full_messages.to_sentence, status: :see_other
        end
      end
    end
  end

  private

  # A comment from a supplier's card: every card of that supplier on the page is refreshed (it may sit in two
  # groups), open, with the new comment; without JavaScript, back to the project page at that supplier
  def supplier_comment
    saved = @message.save
    respond_to do |format|
      format.turbo_stream do
        streams = [turbo_stream.replace_all(".supplier-comments-#{@message.supplier_id}",
                                            partial: "project_messages/supplier_comments",
                                            locals: { project: @project, supplier: @message.supplier, open: true })]
        unless saved
          streams << turbo_stream.append("toasts", partial: "shared/toast",
                                                   locals: { type: :alert,
                                                             message: @message.errors.full_messages.to_sentence })
        end
        render turbo_stream: streams, status: saved ? :ok : :unprocessable_entity
      end
      format.html do
        redirect_to project_path(@project, anchor: "supplier-comments-#{@message.supplier_id}"),
                    alert: (@message.errors.full_messages.to_sentence unless saved), status: :see_other
      end
    end
  end

  # Swap the composer (fresh after a post, with errors after an invalid one)
  def form_stream(message)
    turbo_stream.replace("project_message_form",
                         partial: "projects/thread_form",
                         locals: { project: @project, message: message })
  end

  def respond_rate_limited
    message = t("flashes.application.rate_limited")
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.append("toasts", partial: "shared/toast",
                                                           locals: { type: :alert, message: message }),
               status: :too_many_requests
      end
      format.html { redirect_back_or_to(projects_path, alert: message, status: :see_other) }
      format.any { head :too_many_requests }
    end
  end
end
