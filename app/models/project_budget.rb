# What the awarded contracts represent against the project's budget: the total of every awarded offer (one per
# group, so possibly several suppliers). Amounts in another currency than the budget's are not compared (no
# exchange rate is guessed): the gauge then shows the amounts alone.
class ProjectBudget
  WARN_FROM = 0.8 # share of the budget from which the gauge turns to a warning

  attr_reader :project

  def initialize(project)
    @project = project
  end

  def currency
    @project.budget_currency
  end

  def amount
    @project.budget_amount
  end

  # The awarded offers, in the order they were awarded
  def offers
    @offers ||= @project.awarded_offers.to_a
  end

  # The only awarded offer, when there is exactly one (the common case: one supplier takes everything)
  def offer
    offers.first if offers.one?
  end

  # The total of what the awards are worth (a partial award counts only the groups awarded)
  def awarded
    offers.sum { |awarded_offer| awarded_offer.awarded_amount || 0 } if offers.any?
  end

  # The common currency of the awarded offers: nil when they differ (a blank one is the project's)
  def awarded_currency
    currencies = offers.map { |awarded_offer| awarded_offer.currency.presence || currency }.uniq
    currencies.first if currencies.one?
  end

  def comparable?
    awarded.present? && amount.present? && amount.positive? && awarded_currency == currency
  end

  # 0.0 to anything above 1.0 when the contract is over the budget
  def share
    awarded / amount if comparable?
  end

  def remaining
    amount - awarded if comparable?
  end

  def over?
    comparable? && awarded > amount
  end

  def tone
    return :danger if over?

    share && share >= WARN_FROM ? :warning : :success
  end

  # Titles of the groups no award covers yet (the total is then only part of the project)
  def uncovered_titles
    approval = @project.approvals.approved.last
    return [] unless approval && offers.any?

    groups = approval.snapshot_groups
    approval.uncovered_group_indexes.map { |index| groups[index]["title"] }
  end
end
