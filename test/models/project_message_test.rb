require "test_helper"

class ProjectMessageTest < ActiveSupport::TestCase
  include ActionCable::TestHelper
  include ActiveJob::TestHelper

  setup do
    @buyer = create_user(role: "buyer")
    @project = create_project(user: @buyer)
  end

  test "body is required and capped at 2000 characters" do
    message = @project.project_messages.build(user: @buyer)

    assert_not message.valid?
    message.body = " " * 2001
    assert_not message.valid?
    message.body = "a" * 2000
    assert message.valid?
  end

  test "a new message is pushed live to the conversation" do
    stream = Turbo::StreamsChannel.send(:stream_name_from, [@project, :project_messages])

    assert_broadcasts(stream, 1) { @project.project_messages.create!(user: @buyer, body: "First") }
    assert_broadcasts(stream, 1) { @project.project_messages.create!(user: @buyer, body: "Second") }
  end

  test "a person's message needs an author, Sagasu's answer does not" do
    assert_not @project.project_messages.build(body: "Who wrote this?").valid?

    bot = @project.project_messages.build(body: "Here is where we are", bot: true)
    assert bot.valid?
    assert_equal "Sagasu", bot.author_name
  end

  test "only a person's message with @sagasu summons the assistant" do
    mention = ->(body, **attrs) { @project.project_messages.build(body: body, user: @buyer, **attrs).for_sagasu? }

    assert mention.call("@sagasu where are we?")
    assert mention.call("Hi team, @Sagasu what is missing?")
    assert_not mention.call("Write to contact@sagasu.test please")
    assert_not mention.call("Sagasu is great")
    assert_not mention.call("@sagasu hello", bot: true), "the bot never summons itself"
  end

  test "the question is the message without the mention" do
    message = @project.project_messages.build(user: @buyer, body: "  @sagasu   what is   missing? ")

    assert_equal "what is missing?", message.question
  end

  test "asking Sagasu records a conversation run and queues the answer in the asker's language" do
    I18n.with_locale(:fr) do
      assert_enqueued_with(job: ProjectBotJob) do
        assert_difference -> { @project.ai_runs.conversation.count }, 1 do
          @project.project_messages.create!(user: @buyer, body: "@sagasu où en est-on ?")
        end
      end
    end

    job = enqueued_jobs.find { |entry| entry["job_class"] == "ProjectBotJob" }
    assert_equal "fr", job["arguments"].last
    assert_equal @buyer, @project.ai_runs.conversation.last.user
  end

  test "an ordinary message queues nothing" do
    assert_no_enqueued_jobs(only: ProjectBotJob) do
      @project.project_messages.create!(user: @buyer, body: "Please check the bricks")
    end
  end
end
