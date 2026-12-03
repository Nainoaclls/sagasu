# What the buyer paid before for materials like the ones of a group: the awards of their other projects whose
# frozen group holds a similar material (most words in common). Only what can be pinned on a group is shown: a
# price per group, or an award that covered a single group. A unit price is shown when that group was one
# material. Amounts stay in their own currency (nothing is converted). The buyer's own projects only: prices
# belong to the buyer (OfferPolicy).
class PriceHistory
  Row = Struct.new(:project, :supplier, :group_title, :amount, :currency, :awarded_at, :unit_price, :unit,
                   keyword_init: true)

  LIMIT = 5
  SIMILAR = 0.5 # the share of words two descriptions must have in common
  WORDS = /\p{Latin}{3,}|[\p{Han}\p{Hiragana}\p{Katakana}ー]{2,}/

  # The same search for a group frozen in a submission or built from a group: a Hash with "items" (descriptions)
  Wanted = Struct.new(:project_id, :items)
  WantedItem = Struct.new(:description)

  def self.for_snapshot(project, group, user:, offers: nil)
    items = Array(group["items"]).map { |item| WantedItem.new(item["description"]) }
    new(Wanted.new(project.id, items), user: user, offers: offers)
  end

  # The buyer's awards on their other projects. Loaded once and passed as offers: when several groups are searched.
  def self.awarded_offers_for(user, except_project_id:)
    Offer.joins(approval: :project)
         .where(awarded: true, approvals: { status: "approved" }, projects: { user_id: user.id })
         .where.not(approvals: { project_id: except_project_id })
         .includes(:supplier, approval: :project)
  end

  def initialize(item_group, user:, offers: nil)
    @item_group = item_group
    @user = user
    @offers = offers
  end

  def rows
    @rows ||= past_awards.sort_by(&:awarded_at).reverse.first(LIMIT)
  end

  private

  def past_awards
    return [] if wanted.empty?

    awarded_offers.flat_map { |offer| rows_for(offer) }
  end

  def rows_for(offer)
    groups = offer.approval.snapshot_groups
    offer.awarded_scope.filter_map do |index|
      group = groups[index]
      amount = amount_for(offer, index)
      next unless group && amount && similar?(group)

      build(offer, group, amount)
    end
  end

  def build(offer, group, amount)
    items = Array(group["items"])
    quantity = items.one? ? items.first["quantity"].to_d : 0
    Row.new(project: offer.approval.project, supplier: offer.supplier, group_title: group["title"], amount: amount,
            currency: offer.currency.presence || offer.approval.project.budget_currency,
            awarded_at: offer.awarded_at || offer.updated_at,
            unit_price: (quantity.positive? ? (amount / quantity).round(2) : nil),
            unit: (items.first["unit"] if items.one?))
  end

  # The price of that group within the award, when it can be told
  def amount_for(offer, index)
    return offer.group_price(index) if offer.priced_by_group?

    offer.price if offer.awarded_scope.size == 1
  end

  def similar?(group)
    Array(group["items"]).any? do |item|
      words = words_of(item["description"])
      wanted.any? { |other| (words & other).size.to_f / (words | other).size >= SIMILAR }
    end
  end

  def wanted
    @wanted ||= @item_group.items.map { |item| words_of(item.description) }.reject(&:empty?)
  end

  def words_of(text)
    text.to_s.downcase.scan(WORDS).uniq
  end

  def awarded_offers
    @offers || self.class.awarded_offers_for(@user, except_project_id: @item_group.project_id)
  end
end
