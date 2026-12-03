class Item < ApplicationRecord
  belongs_to :project
  belongs_to :item_group, optional: true

  validates :description, presence: true, length: { maximum: 255 }
  validates :erp_material, :unit_of_measure, length: { maximum: 40 }
  validates :quantity, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  # decimal(14, 3): the database refuses 10^11 and more
  validates :quantity, numericality: { less_than: 10**11, message: :too_large }, allow_nil: true
  validate :group_in_same_project

  UNDO_FIELDS = %i[project_id item_group_id description quantity unit_of_measure erp_material].freeze
  UNDO_WINDOW = 2.minutes

  # Removing a material has no confirmation dialog: the toast offers an undo instead. The token is the
  # material itself, signed and short-lived (nothing is stored), so only the server can mint one.
  def undo_token
    Rails.application.message_verifier(:item_undo).generate(slice(*UNDO_FIELDS).as_json, expires_in: UNDO_WINDOW)
  end

  # The material back in `project`, or nil when the token is forged, expired or from another project.
  # Its group is kept only if it still exists (a regrouping replaces the groups).
  def self.restore_from(token, project)
    fields = Rails.application.message_verifier(:item_undo).verified(token.to_s)
    return unless fields && fields["project_id"] == project.id

    fields["item_group_id"] = nil unless project.item_groups.exists?(fields["item_group_id"])
    project.items.create(fields.except("project_id"))
  end

  # A quantity as people write it (50,000, not 50000.0), also for the string kept in a snapshot.
  # Plain ASCII separators, so it is safe in a PDF (Helvetica) and in an e-mail.
  def self.format_quantity(value, locale: I18n.locale)
    return if value.blank?

    number = BigDecimal(value.to_s)
    number = number.to_i if number.frac.zero?
    # French and Spanish: space before thousands, comma for decimals ("47 000", which the parser reads back)
    comma_decimal = %w[fr es].include?(locale.to_s)
    ActiveSupport::NumberHelper.number_to_delimited(number, delimiter: comma_decimal ? " " : ",",
                                                            separator: comma_decimal ? "," : ".")
  rescue ArgumentError
    value.to_s
  end

  def quantity_label
    return I18n.t("items.quantity_to_confirm") if quantity.nil?

    number = ActiveSupport::NumberHelper.number_to_delimited(quantity.to_i == quantity ? quantity.to_i : quantity.to_f)
    [number, unit_of_measure].compact_blank.join(" ")
  end

  private

  def group_in_same_project
    return if item_group.nil? || item_group.project_id == project_id

    errors.add(:item_group, :same_project)
  end
end
