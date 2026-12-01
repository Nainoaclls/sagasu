# What an offer covers: the groups of the approval's frozen snapshot where its supplier is on the bidder list,
# optionally one price per group, and the award, which is per group (see Offer#award!).
module OfferGroups
  extend ActiveSupport::Concern

  AMOUNT = /\A\d+(\.\d+)?\z/

  included do
    before_validation :total_from_group_prices
    validate :group_prices_are_complete
  end

  # "0" => "300000": blanks are dropped, so an empty form means "no price per group"
  def group_prices=(value)
    hash = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    super(hash.transform_keys(&:to_s).transform_values { |amount| amount.to_s.strip }.compact_blank)
  end

  # The snapshot groups this offer covers: the ones where the supplier is on the bidder list
  def scope_indexes
    approval.group_indexes_for(supplier_id)
  end

  def scope_titles(indexes = scope_indexes)
    groups = approval.snapshot_groups
    indexes.map { |index| groups[index]["title"] }
  end

  def priced_by_group?
    group_prices.present?
  end

  def group_price(index)
    group_prices[index.to_s]&.to_d
  end

  # The groups the award covers (none while the offer is not awarded)
  def awarded_scope
    return [] unless awarded?

    awarded_indexes.presence || scope_indexes
  end

  # What the award is worth: the whole price, or the prices of the groups awarded
  def awarded_amount
    return unless awarded?
    return price unless priced_by_group? && awarded_indexes.present?

    awarded_indexes.sum { |index| group_price(index) || 0 }
  end

  # The other awarded offers that cover a group this award would cover: they give those groups up. An offer
  # from outside the snapshot (no group at all) replaces every award, as it always did.
  def overlapping_awards(indexes = scope_indexes)
    others = approval.offers.where(awarded: true).where.not(id: id).includes(:supplier)
    others.select do |other|
      other_scope = other.awarded_scope
      indexes.empty? || other_scope.empty? || other_scope.intersect?(indexes)
    end
  end

  # An award is per group: several offers can be awarded together when they cover different groups, and an
  # offer priced group by group can be awarded for only some of its groups (groups: positions in the snapshot,
  # nil = all of them). Awarding takes over the groups of an offer already awarded: that one is withdrawn, or
  # keeps the groups left if it is priced by group. The lock makes two awards at once wait for each other.
  # Raises when the offer has no price (callers check awardable?).
  def award!(groups: nil)
    unless awardable?
      errors.add(:price, :blank)
      raise ActiveRecord::RecordInvalid, self
    end

    chosen = chosen_groups(groups)
    approval.with_lock do
      overlapping_awards(chosen).each { |other| other.give_up!(chosen) }
      update!(awarded: true, awarded_at: Time.current, awarded_indexes: chosen == scope_indexes ? [] : chosen)
    end
  end

  # The buyer takes the award back: the groups are open again
  def unaward!
    update!(awarded: false, awarded_at: nil, awarded_indexes: [], award_notified_at: nil)
  end

  # Another award takes some groups: keep the rest when this offer can be split, else withdraw it
  def give_up!(taken)
    remaining = awarded_scope - taken
    if remaining.empty? || !priced_by_group?
      unaward!
    else
      update!(awarded_indexes: remaining)
    end
  end

  private

  # A partial award needs a price for each group: without one the whole offer is awarded
  def chosen_groups(groups)
    return scope_indexes if groups.nil? || !priced_by_group?

    positions = Array(groups).map(&:to_s).grep(/\A\d+\z/).map(&:to_i)
    (positions & scope_indexes).presence || scope_indexes
  end

  # One price per group, all of them or none: the total is then their sum
  def total_from_group_prices
    return unless priced_by_group? && group_prices.values.all?(AMOUNT)

    self.price = group_prices.values.sum(&:to_d)
  end

  def group_prices_are_complete
    return unless priced_by_group?

    unless group_prices.values.all?(AMOUNT)
      errors.add(:group_prices, :invalid)
      return
    end
    errors.add(:group_prices, :incomplete) unless group_prices.keys.map(&:to_i).sort == scope_indexes
  end
end
