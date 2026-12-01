require "csv"

# Every invited supplier's answer for one approval as a CSV the buyer opens in Excel: where each stands, the
# groups they cover, price (and per group), lead time, who typed it, what was awarded. Prices, so only the
# owner gets it (OfferPolicy#export?). A UTF-8 byte order mark makes Excel read Japanese names right, and a
# cell that would be read as a formula is prefixed so it stays text.
class OffersExport
  BOM = "﻿".freeze
  FORMULA_START = /\A[=+\-@\t\r]/

  def initialize(approval, locale: I18n.locale)
    @approval = approval
    @locale = locale
    @groups = approval.snapshot_groups
  end

  def filename
    "sagasu-offers-#{@approval.id}-#{@locale}.csv"
  end

  def render
    I18n.with_locale(@locale) do
      BOM + CSV.generate(force_quotes: false) do |csv|
        csv << headers
        RfqTracking.new(@approval).rows.each { |row| csv << line(row) }
      end
    end
  end

  private

  def headers
    %w[supplier status groups price currency lead_time source received awarded awarded_groups awarded_amount
       comment].map { |key| t("columns.#{key}") }
  end

  def line(row)
    offer = row.offer
    [
      row.supplier.name, I18n.t("reply_tracking.states.#{row.state}"), titles(row.supplier.id),
      offer&.price, currency_of(offer), offer&.lead_time_days, source_of(offer),
      (I18n.l(offer.updated_at.to_date) if offer), yes_no(offer&.awarded?),
      (offer.scope_titles(offer.awarded_scope).join(" / ") if offer&.awarded?), offer&.awarded_amount, offer&.comment
    ].map { |cell| safe(cell) }
  end

  def titles(supplier_id)
    @approval.group_indexes_for(supplier_id).map { |index| @groups[index]["title"] }.join(" / ")
  end

  def currency_of(offer)
    return unless offer&.price.present?

    offer.currency.presence || @approval.project.budget_currency
  end

  def source_of(offer)
    offer && t("source.#{offer.source}")
  end

  def yes_no(value)
    return if value.nil?

    t(value ? "yes" : "no")
  end

  def safe(cell)
    text = cell.is_a?(BigDecimal) ? cell.to_s("F").sub(/\.0\z/, "") : cell
    text.is_a?(String) && text.match?(FORMULA_START) ? "'#{text}" : text
  end

  def t(key)
    I18n.t("offers_csv.#{key}")
  end
end
