# What the awarded contract represents against the project's budget. Amounts in another currency than the
# budget's are not compared (no exchange rate is guessed): the gauge then shows the amount alone.
class ProjectBudget
  WARN_FROM = 0.8 # share of the budget from which the gauge turns to a warning

  def initialize(project)
    @project = project
  end

  def currency
    @project.budget_currency
  end

  def amount
    @project.budget_amount
  end

  def offer
    @offer ||= @project.awarded_offer
  end

  def awarded
    offer&.price
  end

  def awarded_currency
    offer&.currency.presence || currency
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
end
