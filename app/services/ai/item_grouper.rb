module Ai
  # Story 5: groups a project's materials so that each group can go to one type of supplier.
  # Replaces the existing groups. Returns the AiRun that records the call.
  # run: an AiRun created when the job was queued (status "running"); a new one is built when omitted (seeds, tests).
  class ItemGrouper
    def initialize(project:, user:, run: nil)
      @project = project
      @user = user
      @items = project.items.to_a
      @run = run || project.ai_runs.new(user: user, kind: :grouping)
    end

    # The groups in the proposal no longer fit the materials (or it was already decided)
    class StaleProposal < StandardError; end

    def call
      payload = { need: @project.scope, items: @items.map { |item| item_data(item) } }
      groups, status, model, output = ai_groups(payload) || local_groups
      # Groups already exist (edited by hand, suppliers chosen): the result is a proposal, not a replacement
      return propose(groups, status, model, payload) if @project.item_groups.exists?

      run = ActiveRecord::Base.transaction do
        replace_groups(groups)
        @run.update!(model: model, status: status,
                     prompt: "#{Prompts::GROUPING}\n#{payload.to_json}".first(20_000),
                     output: output.to_json.first(20_000))
        @run
      end
      # update_all bypasses loaded records: make the project read the new grouping
      @project.items.reset
      @project.item_groups.reset
      run
    end

    # The buyer accepted a proposal: the groups are replaced as in a direct grouping. Refused when the
    # materials changed since, or the proposal was already decided.
    def apply_proposal!(run)
      ActiveRecord::Base.transaction do
        @project.lock!
        raise StaleProposal unless run.proposal_pending? && run.proposal_current?

        replace_groups(run.proposed_groups)
        run.update!(proposal_state: :applied)
      end
      @project.items.reset
      @project.item_groups.reset
      run
    end

    private

    # Records the proposal on the run and leaves the groups as they are; an older pending proposal is dropped
    def propose(groups, status, model, payload)
      ActiveRecord::Base.transaction do
        @project.ai_runs.grouping.proposal_pending.where.not(id: @run.id).update_all(proposal_state: "dismissed")
        @run.update!(model: model, status: status, proposal_state: :pending,
                     prompt: "#{Prompts::GROUPING}\n#{payload.to_json}".first(20_000),
                     output: { "groups" => groups }.to_json.first(20_000))
      end
      @run
    end

    def item_data(item)
      { id: item.id, description: item.description, quantity: item.quantity_label }
    end

    def ai_groups(payload)
      return unless Client.available?

      data = Client.structured(instructions: Prompts::GROUPING, payload: payload, schema: Prompts::GROUPING_SCHEMA)
      groups = sanitize(Array(data.fetch("groups")))
      groups.any? ? [groups, :succeeded, Client::MODEL, data] : nil
    rescue *Client::ERRORS => e
      Rails.logger.warn("[Ai::ItemGrouper] falling back: #{e.class}")
      nil
    end

    # Keep only real item ids, each once; anything the model forgot goes to "Other materials".
    def sanitize(groups)
      valid_ids = @items.map(&:id)
      used = []
      cleaned = groups.first(Prompts::MAX_GROUPS).filter_map do |group|
        ids = (Array(group["item_ids"]).map(&:to_i) & valid_ids) - used
        used.concat(ids)
        group.merge("item_ids" => ids) if ids.any?
      end
      leftovers = valid_ids - used
      leftovers.any? ? cleaned << leftover_group(leftovers) : cleaned
    end

    def leftover_group(ids)
      { "title" => "Other materials", "description" => "Items to place in a group.",
        "reason" => "Not matched to another group.", "item_ids" => ids }
    end

    def replace_groups(groups)
      @project.item_groups.destroy_all
      groups.each_with_index do |group, index|
        record = @project.item_groups.create!(
          title: group["title"].to_s.squish.first(80).presence || "Materials",
          description: group["description"].to_s.squish.first(500),
          ai_reason: group["reason"].to_s.squish.first(500),
          position: index
        )
        Item.where(id: group["item_ids"], project_id: @project.id).update_all(item_group_id: record.id)
      end
      @project.touch
    end

    def local_groups
      groups = @items.group_by { |item| MaterialCategory.classify(item.description) }.map do |category, items|
        { "title" => MaterialCategory.english_label(category),
          "description" => "#{items.size} item#{'s' if items.size > 1} usually bought from the same type of supplier.",
          "reason" => local_reason(category, items),
          "item_ids" => items.map(&:id) }
      end
      [groups, :fallback, Client::LOCAL_MODEL, { "groups" => groups }]
    end

    def local_reason(category, items)
      words = items.flat_map { |item| item.description.downcase.split }
      keywords = (words & MaterialCategory::CATALOG.dig(category, :keywords).to_a).uniq.first(3)
      return "No clear material type: review these items." if keywords.empty?

      "Grouped by material type (#{keywords.join(', ')})."
    end
  end
end
