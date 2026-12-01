# What the buyer's purchasing looks like over time, from data Sagasu already holds: where the projects stand,
# what was awarded (against the budgets, by supplier and by category), and how long each step takes. Only the
# buyer's own projects. Amounts are never converted between currencies: the tables use the currency most of the
# awards are in, and say when others were left out.
class PurchasingStats
  PERIODS = %w[all 12m 90d].freeze
  TOP = 8

  SupplierRow = Struct.new(:name, :awards, :total, keyword_init: true)
  CategoryRow = Struct.new(:key, :awards, :total, keyword_init: true)
  Fast = Struct.new(:name, :replies, :days, keyword_init: true)
  Timing = Struct.new(:days, :cases, keyword_init: true)

  attr_reader :period

  def initialize(user, period: "all")
    @user = user
    @period = PERIODS.include?(period) ? period : "all"
  end

  def since
    { "12m" => 12.months.ago, "90d" => 90.days.ago }[period]
  end

  # Where the buyer's projects stand right now (not limited by the period)
  def pipeline
    @pipeline ||= begin
      projects = Project.where(user: @user)
      { draft: projects.draft.count, returned: projects.returned.count,
        pending_approval: projects.pending_approval.count,
        in_progress: projects.approved.where(closed_at: nil).count,
        ordered: projects.where.not(closed_at: nil).count }
    end
  end

  def awards?
    awarded.any?
  end

  # Currency the tables are in: the one most awards are in (the yen when it is a tie)
  def currency
    counts = awarded.map { |offer| currency_of(offer) }.tally
    counts.max_by { |code, count| [count, code == "JPY" ? 1 : 0] }&.first
  end

  def other_currencies?
    awarded.any? { |offer| currency_of(offer) != currency }
  end

  def spent
    amount_of(main_offers)
  end

  def awards_count
    main_offers.size
  end

  def by_supplier
    rows = main_offers.group_by(&:supplier).map do |supplier, offers|
      SupplierRow.new(name: supplier.name, awards: offers.size, total: amount_of(offers))
    end
    rows.sort_by { |row| -row.total }.first(TOP)
  end

  def by_category
    rows = main_offers.group_by { |offer| offer.supplier.category }.map do |key, offers|
      CategoryRow.new(key: key, awards: offers.size, total: amount_of(offers))
    end
    rows.sort_by { |row| -row.total }
  end

  # The projects with a budget in the table's currency and something awarded: ProjectBudget says what is
  # comparable (and which groups have no supplier yet)
  def budgets
    @budgets ||= main_offers.map { |offer| offer.approval.project }.uniq.filter_map do |project|
      budget = ProjectBudget.new(project)
      budget if budget.comparable? && budget.currency == currency
    end
  end

  def budget_total
    budgets.sum(&:amount)
  end

  def budget_awarded
    budgets.sum(&:awarded)
  end

  def over_budget_count
    budgets.count(&:over?)
  end

  # Days from the submission to the decision, from the answer asked for to the offer, from the decision to the award
  def approval_time
    timing(approvals.select(&:approved?).filter_map { |approval| days(approval.created_at, approval.decided_at) })
  end

  def reply_time
    timing(reply_days.values.flatten)
  end

  def award_time
    timing(awarded.filter_map { |offer| days(offer.approval.decided_at, offer.awarded_at) })
  end

  # Share of the invitations sent that got an answer
  def reply_rate
    sent = invitations.size
    return if sent.zero?

    answered = invitations.count { |invitation| offer_keys.include?([invitation.approval_id, invitation.supplier_id]) }
    (answered * 100.0 / sent).round
  end

  def invitations_sent
    invitations.size
  end

  # Suppliers who answered at least twice, quickest first
  def fastest
    reply_days.filter_map do |supplier, values|
      next if values.size < 2

      Fast.new(name: supplier.name, replies: values.size, days: median(values))
    end.sort_by(&:days).first(5)
  end

  private

  def awarded
    @awarded ||= begin
      scope = Offer.joins(approval: :project).where(awarded: true, approvals: { status: "approved" },
                                                    projects: { user_id: @user.id })
      scope = scope.where(awarded_at: since..) if since
      scope.includes(:supplier, approval: :project).to_a
    end
  end

  def amount_of(offers)
    offers.sum { |offer| offer.awarded_amount || 0 }
  end

  def main_offers
    @main_offers ||= awarded.select { |offer| currency_of(offer) == currency }
  end

  def currency_of(offer)
    offer.currency.presence || offer.approval.project.budget_currency
  end

  def approvals
    @approvals ||= begin
      scope = Approval.joins(:project).where(projects: { user_id: @user.id })
      scope = scope.where(created_at: since..) if since
      scope.to_a
    end
  end

  def invitations
    @invitations ||= RfqInvitation.where(approval_id: approvals.map(&:id)).where.not(sent_at: nil).to_a
  end

  def offers
    @offers ||= Offer.where(approval_id: approvals.map(&:id)).includes(:supplier).to_a
  end

  def offer_keys
    @offer_keys ||= offers.map { |offer| [offer.approval_id, offer.supplier_id] }
  end

  # Days between the invitation going out and the answer, per supplier
  def reply_days
    @reply_days ||= begin
      sent = invitations.index_by { |invitation| [invitation.approval_id, invitation.supplier_id] }
      offers.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |offer, result|
        invitation = sent[[offer.approval_id, offer.supplier_id]]
        value = invitation && days(invitation.sent_at, offer.created_at)
        result[offer.supplier] << value if value
      end
    end
  end

  def days(from, to)
    return unless from && to && to >= from

    ((to - from) / 1.day).round(1)
  end

  def timing(values)
    Timing.new(days: median(values), cases: values.size)
  end

  def median(values)
    return if values.empty?

    sorted = values.sort
    middle = sorted.size / 2
    (sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0).round(1)
  end
end
