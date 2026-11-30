module Ai
  # Sagasu answering a question asked with @sagasu in a project conversation. The model only sees the
  # project as the people in the conversation see it (facts, materials, groups, candidate suppliers,
  # the approval and the recent messages): never reviews, never offers or prices, never another project.
  # Without AI (no key, switched off, error) a plain summary of the project is posted instead, so the
  # question never stays unanswered. Returns the message posted; the AiRun records the call.
  class ProjectAssistant
    RECENT_MESSAGES = 8

    def initialize(message:, run:)
      @message = message
      @project = message.project
      @run = run
    end

    def call
      payload = { question: @message.question, project: context }
      answer, status, model, output = ai_answer(payload) || local_answer

      # The run first, so that the message (and its live broadcast) already shows how it was written
      @run.update!(model: model, status: status, prompt: "#{Prompts::ASSISTANT}\n#{payload.to_json}".first(20_000),
                   output: output.to_json.first(20_000))
      @project.project_messages.create!(bot: true, ai_run: @run, body: answer)
    end

    private

    def ai_answer(payload)
      return unless Client.available?

      data = Client.structured(instructions: Prompts::ASSISTANT, payload: payload, schema: Prompts::ASSISTANT_SCHEMA)
      answer = data.fetch("answer").to_s.squish.first(1500)
      answer.present? ? [answer, :succeeded, Client::MODEL, data] : nil
    rescue *Client::ERRORS => e
      Rails.logger.warn("[Ai::ProjectAssistant] falling back: #{e.class}")
      nil
    end

    # A plain, deterministic summary: where the project stands and what comes next
    def local_answer
      parts = [I18n.t("bot.local.intro"),
               I18n.t("bot.local.counts", materials: @project.items.size, groups: @project.item_groups.size,
                                          suppliers: @project.selected_suppliers_size),
               I18n.t("bot.local.status", status: I18n.t("projects.statuses.#{@project.status}")),
               local_next_part, I18n.t("bot.local.hint")].compact
      answer = parts.join(" ")
      [answer, :fallback, Client::LOCAL_MODEL, { "answer" => answer }]
    end

    def local_next_part
      step = ProjectNextAction.for(@project)
      return I18n.t("bot.local.next", step: I18n.t("next_action.#{step.key}.title")) if step

      approval = @project.latest_approval
      I18n.t("bot.local.waiting", names: approval.waiting_for_names) if approval&.pending?
    end

    def context
      {
        title: @project.title, need: @project.scope, client: @project.client_name, delivery_area: @project.client_area,
        budget: { amount: @project.budget_amount&.to_f, currency: @project.budget_currency },
        status: @project.status, materials_count: @project.items.size,
        ungrouped_materials: @project.ungrouped_items.size,
        groups: @project.item_groups.includes(:items, group_suppliers: :supplier).map { |group| group_data(group) },
        approval: approval_data, recent_messages: recent_messages
      }
    end

    def group_data(group)
      { title: group.title,
        items: group.items.map { |item| { description: item.description, quantity: item.quantity_label } },
        suppliers: group.group_suppliers.reject(&:rejected_suggestion?).map { |link| supplier_data(link) } }
    end

    def supplier_data(link)
      supplier = link.supplier
      { name: supplier.name, category: supplier.category, prefecture: supplier.prefecture,
        lead_time_days: supplier.lead_time_days, certifications: supplier.certifications,
        on_bidder_list: link.selected? }
    end

    def approval_data
      approval = @project.latest_approval
      return unless approval

      { status: approval.status, circuit: approval.circuit, buyer_comment: approval.snapshot["buyer_comment"],
        steps: approval.steps.map { |step| { approver: step.approver.name, status: step.status } } }
    end

    # Before the question itself, oldest first
    def recent_messages
      @project.project_messages.where.not(id: @message.id).chronological.last(RECENT_MESSAGES).map do |message|
        { from: message.author_name, text: message.body.first(400) }
      end
    end
  end
end
