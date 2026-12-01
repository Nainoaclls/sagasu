# Side-by-side view of the suppliers still in play for one group (bidder list and open suggestions;
# declined suggestions are left out). Reviews are limited to those the viewer may see, and only
# verified ones feed the rating. Missing data stays "to confirm", never a zero.
class SupplierComparison
  Column = Struct.new(:link, :supplier, :delivers, :verified_average, :verified_count, :unverified_count,
                      :offer, keyword_init: true)

  attr_reader :item_group

  def initialize(item_group, user:)
    @item_group = item_group
    @user = user
  end

  def area
    item_group.project.client_area.presence
  end

  def columns
    @columns ||= candidates.map { |link| column_for(link) }
  end

  def comparable?
    columns.size >= 2
  end

  # The candidates that can be put on the map
  def mappable_suppliers
    columns.map(&:supplier).select { |supplier| supplier.latitude.present? && supplier.longitude.present? }
  end

  # The best received price, and the shortest offered lead time, among the candidates. Needs two offers to
  # mean anything; prices only count in the project's currency; a tie marks every supplier tied.
  def cheapest?(column)
    price = price_in_project_currency(column)
    price.present? && prices.size >= 2 && price == prices.min
  end

  def fastest?(column)
    days = column.offer&.lead_time_days
    days.present? && lead_times.size >= 2 && days == lead_times.min
  end

  private

  def prices
    @prices ||= columns.filter_map { |column| price_in_project_currency(column) }
  end

  def lead_times
    @lead_times ||= columns.filter_map { |column| column.offer&.lead_time_days }
  end

  # The offered price in the budget currency: as it is, or converted at the rate the buyer typed in (never guessed)
  def price_in_project_currency(column)
    offer = column.offer
    return unless offer&.price.present?

    item_group.project.in_budget_currency(offer.price, offer.currency)
  end

  def candidates
    item_group.ordered_group_suppliers.reject(&:rejected_suggestion?)
  end

  def column_for(link)
    supplier = link.supplier
    reviews = reviews_by_supplier.fetch(supplier.id, [])
    verified = reviews.select(&:verified?)
    Column.new(link: link, supplier: supplier, delivers: delivery_to_area(supplier), verified_count: verified.size,
               verified_average: (verified.sum(&:rating) / verified.size.to_f if verified.any?),
               unverified_count: reviews.count(&:unverified?), offer: offers_by_supplier[supplier.id])
  end

  # The real offers received after approval (see OffersController), when there are any. Prices belong to the
  # buyer who owns the project (OfferPolicy): an approver comparing the same group does not see them.
  def offers_by_supplier
    @offers_by_supplier ||=
      if item_group.project.user_id == @user.id
        item_group.project.approvals.approved.last&.offers&.index_by(&:supplier_id) || {}
      else
        {}
      end
  end

  # true / false, or nil when the project or the supplier does not say where they deliver
  def delivery_to_area(supplier)
    return if area.nil?
    return true if supplier.delivers_to?(area)

    supplier.delivery_areas.empty? && supplier.prefecture.blank? ? nil : false
  end

  def reviews_by_supplier
    @reviews_by_supplier ||= Review.visible_to(@user).where(supplier_id: candidates.map(&:supplier_id))
                                   .group_by(&:supplier_id)
  end
end
