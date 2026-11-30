require "test_helper"

class ProjectAssistantTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @message = @project.project_messages.create!(user: @buyer, body: "@sagasu where are we?")
    @run = @project.ai_runs.create!(user: @buyer, kind: :conversation)
  end

  def answer_with(data = nil, error: nil)
    seen = {}
    structured = lambda do |instructions:, payload:, schema:|
      seen.merge!(instructions: instructions, payload: payload, schema: schema)
      raise error if error

      data
    end
    with_class_methods(Ai::Client, available?: true, structured: structured) { yield }
    seen
  end

  test "without AI it posts a plain summary, marked as offline, and records the run" do
    reply = Ai::ProjectAssistant.new(message: @message, run: @run).call

    assert reply.bot?
    assert_equal @run, reply.ai_run
    assert_includes reply.body, "Materials: 2"
    assert_includes reply.body, "suppliers on the bidder list: 1"
    assert_includes reply.body, "Status: Draft"
    assert_includes reply.body, "Next step: Send for approval"
    assert @run.reload.fallback?
    assert_equal Ai::Client::LOCAL_MODEL, @run.model
  end

  test "the summary says who the bidder list waits for once it is sent" do
    @project.submit_for_approval!(approver: @approver)

    reply = Ai::ProjectAssistant.new(message: @message, run: @run).call

    assert_includes reply.body, "waiting for Kenji Approver"
    assert_not_includes reply.body, "Next step"
  end

  test "the summary follows the language it is built in" do
    reply = I18n.with_locale(:fr) { Ai::ProjectAssistant.new(message: @message, run: @run).call }

    assert_includes reply.body, "Matériaux : 2"
    assert_includes reply.body, "Prochaine étape"
  end

  test "with AI the answer is the model's, cleaned up, and the run keeps the prompt and the answer" do
    seen = answer_with({ "answer" => "  Two materials,\n one bidder." }) do
      @reply = Ai::ProjectAssistant.new(message: @message, run: @run).call
    end

    assert_equal "Two materials, one bidder.", @reply.body
    assert @run.reload.succeeded?
    assert_equal Ai::Client::MODEL, @run.model
    assert_includes @run.prompt, "Sagasu"
    assert_equal Ai::Prompts::ASSISTANT, seen[:instructions]
    assert_equal Ai::Prompts::ASSISTANT_SCHEMA, seen[:schema]
  end

  test "the model sees the question without the mention, and only the project as the conversation sees it" do
    @project.project_messages.create!(user: @approver, body: "Please add a second mason")
    @project.project_messages.create!(bot: true, body: "Earlier answer")
    seen = answer_with({ "answer" => "ok" }) { Ai::ProjectAssistant.new(message: @message, run: @run).call }

    project = seen[:payload][:project]
    assert_equal "where are we?", seen[:payload][:question]
    assert_equal @project.title, project[:title]
    assert_equal %i[approval budget client delivery_area groups materials_count need recent_messages status title
                    ungrouped_materials], project.keys.sort, "no reviews, no offers, nothing from other projects"
    assert_equal ["Kenji Approver", "Sagasu"], project[:recent_messages].pluck(:from), "oldest first"
    assert_not(project[:recent_messages].any? { |entry| entry[:text].include?("where are we") }, "not the question itself")
    assert_equal %i[lead_time_days name on_bidder_list prefecture category certifications].sort,
                 project[:groups].first[:suppliers].first.keys.sort
  end

  test "an approval in progress is part of what the model sees" do
    @project.submit_for_approval!(approvers: [@approver, create_user(role: "approver", name: "Marie Approver")],
                                  circuit: "sequential")
    seen = answer_with({ "answer" => "ok" }) { Ai::ProjectAssistant.new(message: @message, run: @run).call }

    approval = seen[:payload][:project][:approval]
    assert_equal "sequential", approval[:circuit]
    assert_equal [["Kenji Approver", "pending"], ["Marie Approver", "waiting"]],
                 approval[:steps].map { |step| step.values_at(:approver, :status) }
  end

  test "a blank answer or a failing model falls back to the summary" do
    answer_with({ "answer" => "   " }) { Ai::ProjectAssistant.new(message: @message, run: @run).call }
    assert @run.reload.fallback?

    other_run = @project.ai_runs.create!(user: @buyer, kind: :conversation)
    reply = nil
    answer_with(error: Faraday::ConnectionFailed.new("offline")) do
      reply = Ai::ProjectAssistant.new(message: @message, run: other_run).call
    end
    assert other_run.reload.fallback?
    assert_includes reply.body, "Materials: 2"
  end
end
