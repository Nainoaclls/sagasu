module ProjectsHelper
  # Badge tone + icon per status; the label comes from the locales at render time
  STATUS_BADGES = {
    "draft" => [:neutral, "fa-pen"],
    "pending_approval" => [:warning, "fa-hourglass-half"],
    "approved" => [:success, "fa-circle-check"],
    "returned" => [:danger, "fa-rotate-left"]
  }.freeze

  APPROVAL_BADGES = {
    "pending" => [:warning, "fa-hourglass-half"],
    "approved" => [:success, "fa-circle-check"],
    "returned" => [:danger, "fa-rotate-left"],
    "withdrawn" => [:neutral, "fa-ban"]
  }.freeze

  STEPS = %i[materials groups suppliers approval].freeze
  # The section of the project page where each step is worked on
  STEP_SECTIONS = { materials: "materials", groups: "groups", suppliers: "groups", approval: "bidder_list" }.freeze

  def project_status_badge(project)
    tone, icon_name = STATUS_BADGES.fetch(project.status)
    badge(tone, icon_name, t("projects.statuses.#{project.status}"))
  end

  def approval_status_badge(approval)
    tone, icon_name = APPROVAL_BADGES.fetch(approval.status)
    badge(tone, icon_name, t("approvals.statuses.#{approval.status}"))
  end

  # :done, :current or :todo for one step of the journey
  def step_state(project, step)
    current = STEPS.index(project.progress_step)
    index = STEPS.index(step)
    return :done if project.approved? || index < current
    return :current if index == current

    :todo
  end

  def ai_overlay_message(kind)
    t("projects.ai_overlay.#{kind}")
  end
end
