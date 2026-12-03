# A rough budget from what the buyer paid before (PriceHistory: their own awards only). For each group, the median
# of past amounts for similar materials, put in the budget currency (another currency only at the buyer's own rate,
# else left out). When the past group and this one are a single material in the same unit, the past unit price times
# today's quantity is used instead. A hint for the buyer, never a figure Sagasu decides on.
class BudgetEstimate
  Line = Struct.new(:title, :amount, :samples, keyword_init: true)

  # An offer this many times the estimate (or more) is flagged as above past prices
  ABOVE_FROM = 1.25

  def initialize(project, user:)
    @project = project
    @user = user
  end

  # One line per group that has a history
  def lines
    @lines ||= @project.item_groups.filter_map { |group| line_for(snapshot_of(group)) }
  end

  def total
    lines.sum(&:amount) if lines.any?
  end

  def groups_count
    @project.item_groups.size
  end

  # How far above past prices an offer is, as a share (0.32 for 32 % above), when it is ABOVE_FROM times the
  # estimate or more. Nil when it is not, or when the history cannot tell for every group the offer covers.
  def offer_excess(offer)
    return if offer.price.blank?

    estimate = estimate_for(offer)
    price = @project.in_budget_currency(offer.price, offer.currency)
    return unless estimate&.positive? && price

    ratio = price / estimate
    ratio - 1 if ratio >= ABOVE_FROM
  end

  private

  def estimate_for(offer)
    groups = offer.approval.snapshot_groups
    amounts = offer.scope_indexes.map { |index| groups[index] && line_for(groups[index])&.amount }
    amounts.sum if amounts.any? && amounts.none?(&:nil?)
  end

  def line_for(group)
    rows = PriceHistory.for_snapshot(@project, group, user: @user, offers: offers).rows
    amounts = rows.filter_map { |row| amount_for(row, group) }
    return if amounts.empty?

    Line.new(title: group["title"], amount: median(amounts).round, samples: amounts.size)
  end

  def amount_for(row, group)
    items = Array(group["items"])
    item = items.first if items.one?
    quantity = item && item["quantity"].to_d
    value = if row.unit_price && quantity&.positive? && item["unit"].to_s == row.unit.to_s
              row.unit_price * quantity
            else
              row.amount
            end
    @project.in_budget_currency(value, row.currency)
  end

  def snapshot_of(group)
    { "title" => group.title,
      "items" => group.items.map do |item|
        { "description" => item.description, "quantity" => item.quantity&.to_s, "unit" => item.unit_of_measure }
      end }
  end

  def median(values)
    sorted = values.sort
    middle = sorted.size / 2
    sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
  end

  def offers
    @offers ||= PriceHistory.awarded_offers_for(@user, except_project_id: @project.id).to_a
  end
end
