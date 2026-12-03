require "csv"

# The placed order as a CSV an ERP can import: one line per material awarded, with the supplier, the group, the
# quantity and unit, and the amounts. Headers are fixed English keys whatever the screen language, so an import
# is mapped once. group_amount is on the first line of each group when the offer priced that group; offer_amount
# (what the award is worth) on the first line of each supplier, so summing either column never counts twice.
# Prices, so only the owner gets it (ProjectPolicy#order_export?).
class OrderExport
  include CsvCells

  HEADERS = %w[erp_reference project order_date supplier supplier_country supplier_email group line description
               quantity unit group_amount offer_amount currency lead_time_days promised_on].freeze

  def initialize(project)
    @project = project
  end

  def filename
    "sagasu-order-#{@project.erp_rfq.presence&.parameterize || @project.id}.csv"
  end

  def render
    BOM + CSV.generate do |csv|
      csv << HEADERS
      @project.awarded_offers.includes(approval: :project).each { |offer| lines_for(offer).each { |line| csv << line } }
    end
  end

  private

  def lines_for(offer)
    groups = offer.approval.snapshot_groups
    rows = offer.awarded_scope.flat_map do |index|
      group = groups[index] or next []
      Array(group["items"]).each_with_index.map do |item, position|
        line(offer, group, item, position, (group_amount(offer, index) if position.zero?))
      end
    end
    rows.first[12] = safe(offer.awarded_amount) if rows.any? # offer_amount, once per supplier
    rows
  end

  def line(offer, group, item, position, amount)
    [
      @project.erp_rfq, @project.title, I18n.l(@project.closed_at.to_date, format: :default, locale: :en),
      offer.supplier.name, offer.supplier.country, offer.supplier.email, group["title"], position + 1,
      item["description"], item["quantity"].presence && BigDecimal(item["quantity"]), item["unit"], amount, nil,
      offer.currency.presence || @project.budget_currency, offer.lead_time_days, offer.promised_on&.iso8601
    ].map { |cell| safe(cell) }
  end

  def group_amount(offer, index)
    return offer.group_price(index) if offer.priced_by_group?

    offer.price if offer.awarded_scope.one?
  end
end
