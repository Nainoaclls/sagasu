class Project < ApplicationRecord
  CURRENCIES = Country::CURRENCIES
  # Plans and specifications the suppliers get with the request: PDF or image, not too many, not too big
  DOCUMENT_TYPES = %w[application/pdf image/png image/jpeg].freeze
  MAX_DOCUMENTS = 10
  MAX_DOCUMENT_SIZE = 10.megabytes
  RATE = /\A\d+(\.\d+)?\z/

  belongs_to :user
  has_many :items, -> { order(:id) }, dependent: :destroy, inverse_of: :project
  has_many :item_groups, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :project
  has_many :group_suppliers, through: :item_groups
  has_many :approvals, -> { order(:created_at) }, dependent: :destroy, inverse_of: :project
  has_many :ai_runs, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_many :project_messages, dependent: :destroy
  has_many :reviews, dependent: :nullify
  has_many_attached :documents

  enum :status, { draft: "draft", pending_approval: "pending_approval",
                  approved: "approved", returned: "returned" }, default: "draft", validate: true

  validates :title, presence: true, length: { maximum: 120 }
  validates :scope, length: { maximum: 2000 }
  validates :buyer_comment, length: { maximum: 1000 }
  validates :budget_currency, inclusion: { in: CURRENCIES }
  validates :budget_amount, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  # decimal(14, 2): the database refuses 10^12 and more
  validates :budget_amount, numericality: { less_than: 10**12, message: :too_large }, allow_nil: true
  validate :documents_are_acceptable
  validate :exchange_rates_are_rates
  # A rate is about the budget currency: changing it makes the typed rates meaningless
  before_validation { self.exchange_rates = {} if budget_currency_changed? && persisted? && !exchange_rates_changed? }

  # "USD" => "150": one unit of that currency is worth that much of the budget currency. Blanks are dropped, and so
  # is the budget currency itself (it is worth 1).
  def exchange_rates=(value)
    hash = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    super(hash.transform_keys(&:to_s).transform_values { |rate| rate.to_s.strip }.compact_blank
              .except(budget_currency.to_s))
  end

  # How much of the budget currency one unit of this currency is worth: 1 for the budget currency itself, the rate
  # typed in for another one, nil when there is none (never a guess). A blank currency is the budget's.
  def budget_rate_for(code)
    return 1 if code.blank? || code == budget_currency

    rate = exchange_rates[code.to_s]
    rate.to_d if rate.to_s.match?(RATE) && rate.to_d.positive?
  end

  # The currencies the rate form shows first: the usual ones, those already given a rate and those the offers
  # came in; [first, the others]. The budget currency stays in the lists (the form hides its row).
  MAIN_RATE_CURRENCIES = %w[JPY USD EUR].freeze

  def rate_currency_groups
    wanted = MAIN_RATE_CURRENCIES + exchange_rates.keys + offer_currencies
    first = CURRENCIES.select { |code| wanted.include?(code) }
    [first, CURRENCIES - first]
  end

  def offer_currencies
    return [] unless persisted?

    Offer.joins(:approval).where(approvals: { project_id: id }).where.not(currency: [nil, ""]).distinct.pluck(:currency)
  end

  # An amount in any currency expressed in the budget currency, or nil when no rate is known
  def in_budget_currency(amount, code)
    rate = budget_rate_for(code)
    amount * rate if amount && rate
  end

  # Projects a user may open: their own, and those they were asked to approve.
  scope :involving, lambda { |user|
    # An approver keeps access to what they decided on, but not to a submission the buyer withdrew
    live = Approval.where.not(status: "withdrawn")
    where(user: user).or(where(id: live.where(approver: user).select(:project_id)))
                     .or(where(id: ApprovalStep.where(approver_id: user.id)
                                               .joins(:approval).merge(live).select("approvals.project_id")))
  }
  scope :recent_first, -> { order(updated_at: :desc) }

  # Virtual attribute: a pasted material list becomes items (see MaterialListParser).
  attr_reader :materials_text

  def materials_text=(text)
    @materials_text = text
    MaterialListParser.parse(text).each { |attributes| items.build(attributes) }
  end

  def editable?
    draft? || returned?
  end

  # A fresh draft for `user` from this project as a template: details, materials and groups are copied;
  # suppliers, approvals and AI runs are not (the new list is searched and approved on its own).
  def duplicate_for(user)
    copy = user.projects.new(slice(:scope, :client_name, :client_area, :budget_amount, :budget_currency)
                               .merge(title: I18n.t("project_management.copy_title", title: title).truncate(120)))
    transaction do
      copy.save!
      groups = item_groups.to_h { |group| [group.id, copy.item_groups.create!(group.slice(:title, :description))] }
      items.each do |item|
        copy.items.create!(item.slice(:description, :quantity, :unit_of_measure, :erp_material)
                               .merge(item_group: groups[item.item_group_id]))
      end
    end
    copy
  end

  def ungrouped_items
    items.select { |item| item.item_group_id.nil? }
  end

  def selected_group_suppliers
    group_suppliers.where(selected: true)
  end

  def selected_suppliers_count
    selected_group_suppliers.count
  end

  # Same count from preloaded groups (dashboard cards, no extra query)
  def selected_suppliers_size
    item_groups.sum { |group| group.group_suppliers.count(&:selected?) }
  end

  # Suppliers on the bidder list that the company no longer works with (a warning, not a blocker)
  def inactive_selected_suppliers
    item_groups.flat_map { |group| group.group_suppliers.select(&:selected?).map(&:supplier) }
               .reject(&:active?).uniq
  end

  # Suppliers on the bidder list with a certificate expired or expiring soon (a warning, not a blocker):
  # { supplier => :expired or :expiring }, the worst state of each supplier
  def certificate_issues
    selected = item_groups.flat_map { |group| group.group_suppliers.select(&:selected?).map(&:supplier) }.uniq
    selected.each_with_object({}) do |supplier, issues|
      state = (%i[expired expiring] & supplier.homologations.map(&:state)).first
      issues[supplier] = state if state
    end
  end

  # Groups nobody was chosen for yet. Not a blocker (one supplier is enough to send), but worth a warning.
  def groups_without_suppliers
    item_groups.reject { |group| group.group_suppliers.any?(&:selected?) }
  end

  # The latest regrouping the buyer has not decided on yet, if it still fits the materials
  def pending_grouping_proposal
    run = ai_runs.grouping.proposal_pending.order(:created_at).last
    run if run&.proposal_current?
  end

  # Background AI work in progress (see GroupItemsJob, SuggestSuppliersJob)
  def grouping_in_progress?
    ai_runs.grouping.in_progress.exists?
  end

  def suggesting_group_ids
    @suggesting_group_ids ||= ai_runs.supplier_suggestion.in_progress.pluck(:item_group_id)
  end

  def latest_approval
    approvals.last
  end

  # The order is placed once the contract is awarded: the project stays approved, only a date says it is done
  def closed?
    closed_at.present?
  end

  # The contracts awarded on the approved bidder list: one offer per group, so possibly several suppliers
  def awarded_offers
    Offer.joins(:approval).where(awarded: true, approvals: { project_id: id, status: "approved" })
         .includes(:supplier).order(:awarded_at, :id)
  end

  scope :unarchived, -> { where(archived_at: nil) }
  scope :archived, -> { where.not(archived_at: nil) }

  def archived?
    archived_at.present?
  end

  # Put away a finished project (not while the approvers are waiting on it); nothing is deleted
  def archive!
    if pending_approval?
      errors.add(:base, :cannot_archive)
      raise ActiveRecord::RecordInvalid, self
    end

    update!(archived_at: archived_at || Time.current)
  end

  def unarchive!
    update!(archived_at: nil)
  end

  def documents_are_acceptable
    errors.add(:documents, :too_many, count: MAX_DOCUMENTS) if documents.size > MAX_DOCUMENTS
    documents.each do |document|
      name = document.filename.to_s
      errors.add(:documents, :type, name: name) unless DOCUMENT_TYPES.include?(document.content_type)
      next unless document.byte_size > MAX_DOCUMENT_SIZE

      errors.add(:documents, :too_big, name: name, size: MAX_DOCUMENT_SIZE / 1.megabyte)
    end
  end

  def exchange_rates_are_rates
    exchange_rates.each do |code, rate|
      errors.add(:exchange_rates, :unknown_currency, currency: code) unless CURRENCIES.include?(code)
      errors.add(:exchange_rates, :not_a_rate, currency: code) unless rate.to_s.match?(RATE) && rate.to_d.positive?
    end
  end

  def place_order!
    unless approved? && !closed? && awarded_offers.exists?
      errors.add(:base, :cannot_place_order)
      raise ActiveRecord::RecordInvalid, self
    end

    update!(closed_at: Time.current)
    # The order is placed: this is when the buyer knows how the supplier did, so they are asked to rate it
    Notification.notify_coalesced!(user: user, project: self, kind: :review_request) if suppliers_to_review.any?
  end

  # The suppliers that were awarded a contract on this project and that the owner has not rated since the order
  # was placed (a review shared with the whole organization counts, it need not be tied to the project)
  def suppliers_to_review
    return [] unless closed?

    rated = Review.where(user_id: user_id, created_at: closed_at..).pluck(:supplier_id)
    awarded_offers.map(&:supplier).uniq.reject { |supplier| rated.include?(supplier.id) }
  end

  # Where the buyer is asked for reviews: the order is placed (the contract is done), and not put away
  def review_requested?
    closed? && !archived?
  end

  def reopen_order!
    update!(closed_at: nil)
  end

  # Everyone in the conversation: the owner and the approvers of every approval that was not withdrawn
  # (the same people Project.involving lets in)
  def conversation_participants
    live = approvals.reject(&:withdrawn?)
    ids = live.flat_map { |approval| approval.steps.map(&:approver_id) + [approval.approver_id] }
    User.where(id: [user_id, *ids].uniq)
  end

  def pending_approval_record
    approvals.pending.last
  end

  # Where the buyer is in the journey, for the progress stepper.
  def progress_step
    return :approval if pending_approval? || approved?
    return :materials if items.empty?
    return :groups if item_groups.empty?
    return :suppliers if selected_suppliers_count.zero?

    :approval
  end

  def submission_blockers
    blockers = []
    blockers << I18n.t("projects.submission_blockers.no_materials") if items.empty?
    blockers << I18n.t("projects.submission_blockers.no_groups") if item_groups.empty?
    blockers << I18n.t("projects.submission_blockers.no_suppliers") if selected_suppliers_count.zero?
    blockers << I18n.t("projects.submission_blockers.ungrouped", count: ungrouped_items.size) if ungrouped_items.any?
    blockers
  end

  def ready_for_approval?
    editable? && submission_blockers.empty?
  end

  # Story 12: freeze the bidder list and hand it to one or several approvers, in parallel or
  # in sequence (circuit). Only the steps that can act right away are notified.
  def submit_for_approval!(approver: nil, approvers: nil, circuit: "parallel", comment: nil, due_on: nil)
    approvers = Array(approvers.presence || approver)
    transaction do
      # Row lock: two clicks cannot create two pending approvals. Fresh associations for the checks.
      lock!
      [items, item_groups, approvals].each(&:reset)
      ensure_ready_for_approval!
      ensure_valid_circuit!(approvers)

      update!(status: :pending_approval, buyer_comment: comment.presence || buyer_comment)
      approval = approvals.create!(approver: approvers.first, circuit: circuit.presence || "parallel",
                                   snapshot: build_snapshot, decision_due_on: due_on)
      create_circuit_steps(approval, approvers)
      approval
    end
  end

  private

  # One step per approver: all pending at once in parallel, only the first in sequence.
  def create_circuit_steps(approval, approvers)
    approvers.each_with_index do |step_approver, position|
      status = approval.parallel? || position.zero? ? :pending : :waiting
      approval.steps.create!(approver: step_approver, position: position, status: status)
    end
    approval.steps.each do |step|
      next unless step.pending?
      next if approval.hand_over_if_away!(step) # an approver away: their stand-in is told instead

      Notification.notify!(user: step.approver, project: self, kind: :submitted, actor: user)
    end
  end

  def ensure_ready_for_approval!
    return if ready_for_approval?

    errors.add(:base,
               submission_blockers.to_sentence.presence || I18n.t("projects.submission_blockers.cannot_submit"))
    raise ActiveRecord::RecordInvalid, self
  end

  # A circuit needs at least one approver, all distinct, all with the approver role.
  def ensure_valid_circuit!(approvers)
    valid = approvers.present? && approvers.uniq.size == approvers.size && approvers.all?(&:approver?)
    return if valid

    errors.add(:base, :invalid_circuit)
    raise ActiveRecord::RecordInvalid, self
  end

  public

  # What the approver approves: groups, items and selected suppliers at submission time.
  def build_snapshot
    {
      "submitted_at" => Time.current.iso8601,
      "title" => title,
      "buyer" => user.name,
      "buyer_comment" => buyer_comment,
      "groups" => item_groups.includes(:items, group_suppliers: :supplier).map(&:to_snapshot),
      # The documents attached when the list is sent: what the suppliers invited get, whatever happens to them later
      "documents" => documents.attachments.includes(:blob).map do |document|
        { "blob_id" => document.blob_id, "filename" => document.filename.to_s, "byte_size" => document.byte_size,
          "content_type" => document.content_type }
      end
    }
  end
end
