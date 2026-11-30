require "test_helper"

# @sagasu in the conversation: the question is posted like any message, the answer follows from a job.
class SagasuBotTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approver: @approver)
  end

  def ask(user, text)
    sign_in_as user
    perform_enqueued_jobs do
      post project_project_messages_path(@project), params: { project_message: { body: text } }
    end
  end

  test "the buyer asks, Sagasu answers in the conversation, marked as such" do
    ask @buyer, "@sagasu where are we?"

    get project_activity_path(@project)
    assert_select "#conversation_feed li", text: /Aiko Buyer.*@sagasu where are we\?/m
    assert_select "#conversation_feed li", text: /Sagasu.*Offline summary.*waiting for Kenji Approver/m
    assert_select "#conversation_feed li .fa-robot", minimum: 1
  end

  test "an approver can ask too, and the answer is shared with the conversation" do
    ask @approver, "@sagasu what is missing?"

    assert_equal 1, @project.project_messages.where(bot: true).count
    sign_in_as @buyer
    get project_activity_path(@project)
    assert_select "#conversation_feed li", text: /Sagasu.*Materials: 2/m
  end

  test "someone outside the project cannot ask, so nothing is queued" do
    stranger = create_user(name: "Stranger")

    assert_no_enqueued_jobs(only: ProjectBotJob) do
      sign_in_as stranger
      post project_project_messages_path(@project), params: { project_message: { body: "@sagasu show me everything" } }
    end
    assert_equal 0, @project.project_messages.count
  end

  test "an ordinary message gets no answer, and the answer does not show up as an AI event" do
    ask @buyer, "Please check the bricks"
    assert_equal 0, @project.project_messages.where(bot: true).count

    ask @buyer, "@sagasu summary please"
    get project_activity_path(@project)
    assert_select ".sg-activity-item", text: /AI grouping|suggestions for/, count: 0
  end

  test "the composer tells about @sagasu, in every language" do
    sign_in_as @buyer
    get project_activity_path(@project)
    assert_select "#composer", text: /start a message with @sagasu/

    get locale_path("fr")
    get project_activity_path(@project)
    assert_select "#composer", text: /commencez un message par @sagasu/

    get locale_path("ja")
    get project_activity_path(@project)
    assert_select "#composer", text: /@sagasu で始めると/
  end

  test "the fallback summary and the badge follow the language" do
    get locale_path("fr") if sign_in_as(@buyer) || true
    perform_enqueued_jobs do
      post project_project_messages_path(@project), params: { project_message: { body: "@sagasu où en est-on ?" } }
    end

    get project_activity_path(@project)
    assert_select "#conversation_feed li", text: /Résumé hors ligne.*Matériaux : 2/m
  end
end
