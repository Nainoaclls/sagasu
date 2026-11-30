require "test_helper"

class ProjectBotJobTest < ActiveJob::TestCase
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_ready_project(user: @buyer)
    @message = @project.project_messages.create!(user: @buyer, body: "@sagasu where are we?")
    @run = @project.ai_runs.conversation.last
  end

  test "it posts Sagasu's answer in the asker's language" do
    ProjectBotJob.perform_now(@run, @message, "fr")

    reply = @project.project_messages.where(bot: true).last
    assert_includes reply.body, "Matériaux : 2"
    assert_equal @run, reply.ai_run
    assert @run.reload.fallback?
  end

  test "when something breaks it says so instead of staying silent, and the run is marked failed" do
    with_class_methods(Ai::ProjectAssistant, new: ->(**) { raise "boom" }) do
      assert_difference -> { @project.project_messages.where(bot: true).count }, 1 do
        ProjectBotJob.perform_now(@run, @message, "en")
      end
    end

    assert @run.reload.failed?
    assert_includes @project.project_messages.where(bot: true).last.body, "could not answer"
  end

  test "asking with @sagasu runs the whole chain" do
    perform_enqueued_jobs do
      @project.project_messages.create!(user: @buyer, body: "@sagasu what is missing?")
    end

    assert_equal 1, @project.project_messages.where(bot: true).count
    assert_equal 2, @project.ai_runs.conversation.count # the one of setup (queued, not performed) and this one
  end
end
