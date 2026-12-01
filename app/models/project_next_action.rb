# The one thing the buyer should do next on a project they can still edit, so the page never leaves
# them guessing from the stepper. Nothing to show once the project is with an approver or approved
# (the approval banner and the invitations link take over).
class ProjectNextAction
  # key: the locale entry; target: id of the section to jump to (and open); generate: the AI grouping button
  Step = Struct.new(:key, :target, :generate, :remaining, keyword_init: true)

  def self.for(project)
    new(project).step
  end

  def initialize(project)
    @project = project
  end

  def step
    return unless @project.editable?
    return Step.new(key: :add_materials, target: "materials") if @project.items.empty?
    return Step.new(key: :grouping) if @project.grouping_in_progress?
    return Step.new(key: :review_proposal, target: "groups") if @project.pending_grouping_proposal
    return Step.new(key: :group, generate: true) if @project.item_groups.empty?

    ungrouped = @project.ungrouped_items.size
    return Step.new(key: :ungrouped, target: "materials", remaining: ungrouped) if ungrouped.positive?
    return Step.new(key: :pick_suppliers, target: "groups") if @project.selected_suppliers_size.zero?

    Step.new(key: :send, target: "bidder_list")
  end
end
